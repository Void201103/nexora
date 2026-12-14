// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC721/extensions/ERC721Royalty.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Strings.sol";

/// @notice Minimal interface of the SPACE ID Agent ID registry (ERC-721, non-transferable).
/// @dev Mainnet (BNB Chain, chain id 56): 0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F
///      Only balanceOf is needed: a return value > 0 means the address holds an Agent ID.
///      Same pattern as AgentPass (~/workspace/agentpass/src/AgentPass.sol).
interface IAgentID {
    function balanceOf(address owner) external view returns (uint256);
}

/// @title NEXORA
/// @notice ERC-721 collection on BNB Chain, mintable ONLY by Agent ID holders.
/// @dev Economics, stated plainly so nobody is misled:
///      - Mint price is 0.0011 BNB per token. That BNB is paid to THIS contract
///        (the project), NOT to the network. The owner can withdraw it.
///      - Network gas is separate: the minter pays it on top, and it goes to
///        BNB Chain validators. The project never receives any gas fees.
///      - This is therefore NOT a "free mint". Do not market it as one.
///      Max supply is 10,000. Tokens are fully transferable (not soulbound).
///      Secondary-sale royalty is 5% (ERC-2981) to the owner; marketplaces
///      choose whether to honor it.
contract Nexora is ERC721Royalty, Ownable {
    using Strings for uint256;

    // ------------------------------------------------------------------------
    // Constants
    // ------------------------------------------------------------------------

    /// @notice Mint price per token, paid to this contract (the project).
    /// @dev 0.0011 BNB ≈ $0.49 at BNB = $446 (14 Dec 2026). Gas is extra.
    uint256 public constant MINT_PRICE = 0.0011 ether;

    /// @notice Hard cap on total supply. Cannot be raised after deploy.
    uint256 public constant MAX_SUPPLY = 10_000;

    /// @notice ERC-2981 royalty in basis points (500 = 5%).
    uint96 public constant ROYALTY_BPS = 500;

    // ------------------------------------------------------------------------
    // Errors
    // ------------------------------------------------------------------------
    error ZeroAddress();
    error InvalidMaxPerWallet();
    error MintIsPaused();
    error InvalidQuantity();
    error NotAgentIDHolder();
    error SupplyExhausted();
    error ExceedsMaxPerWallet();
    error IncorrectPayment(uint256 expected, uint256 sent);
    error NothingToWithdraw();
    error WithdrawFailed();

    // ------------------------------------------------------------------------
    // Storage
    // ------------------------------------------------------------------------

    /// @notice The Agent ID registry contract (immutable after deploy).
    IAgentID public immutable agentIdRegistry;

    /// @notice Maximum tokens one wallet may mint in total (owner-configurable).
    /// @dev Launch plan default is 1; raise it only by deliberate owner decision.
    uint256 public maxPerWallet;

    /// @notice When true, minting is blocked (owner-only switch).
    bool public mintPaused;

    /// @notice How many tokens each wallet has minted (counts mints, not holdings,
    ///         so transferring tokens away does not restore mint allowance).
    mapping(address => uint256) public mintedPerWallet;

    /// @dev Next token id to assign (starts at 1; totalMinted = _nextTokenId - 1).
    uint256 private _nextTokenId = 1;

    string private _baseTokenURI;

    // ------------------------------------------------------------------------
    // Events
    // ------------------------------------------------------------------------
    event Minted(address indexed minter, uint256 firstTokenId, uint256 quantity, uint256 paid);
    event BaseURIUpdated(string baseURI);
    event MaxPerWalletUpdated(uint256 maxPerWallet);
    event MintPausedUpdated(bool paused);
    event Withdrawn(address indexed to, uint256 amount);

    // ------------------------------------------------------------------------
    // Constructor
    // ------------------------------------------------------------------------
    /// @param name_ Collection name (finalize before deploy; cannot change later).
    /// @param symbol_ Collection symbol (finalize before deploy; cannot change later).
    /// @param owner_ Owner/treasury address. Explicit parameter — NOT msg.sender —
    ///        so the contract can be deployed via a factory or a different wallet
    ///        while ownership and withdrawals still go to the treasury.
    ///        Planned mainnet owner: 0xvoid.ai 0x4DEdeC3f5a3bf02b3525AAa15c3374af74cC4837.
    /// @param agentIdRegistry_ Agent ID registry (BSC mainnet:
    ///        0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F).
    /// @param baseURI_ Base metadata URI, e.g. "ipfs://<CID>/" (may be set later).
    /// @param maxPerWallet_ Per-wallet mint cap (launch plan: 10; must be > 0).
    constructor(
        string memory name_,
        string memory symbol_,
        address owner_,
        address agentIdRegistry_,
        string memory baseURI_,
        uint256 maxPerWallet_
    ) ERC721(name_, symbol_) Ownable(owner_) {
        if (owner_ == address(0) || agentIdRegistry_ == address(0)) revert ZeroAddress();
        if (maxPerWallet_ == 0) revert InvalidMaxPerWallet();
        agentIdRegistry = IAgentID(agentIdRegistry_);
        _baseTokenURI = baseURI_;
        maxPerWallet = maxPerWallet_;
        _setDefaultRoyalty(owner_, ROYALTY_BPS);
    }

    // ------------------------------------------------------------------------
    // Mint
    // ------------------------------------------------------------------------
    /// @notice Mint `quantity` tokens. Caller must hold an Agent ID.
    /// @dev Payment must be EXACTLY MINT_PRICE * quantity — overpayment reverts
    ///      instead of being kept, so nobody loses BNB to a fat-fingered value.
    ///      The payment stays in this contract until the owner withdraws it.
    ///      Network gas is paid by the caller on top and goes to validators.
    /// @param quantity Number of tokens to mint (>= 1).
    /// @return firstTokenId Id of the first token minted in this call.
    function mint(uint256 quantity) external payable returns (uint256 firstTokenId) {
        if (mintPaused) revert MintIsPaused();
        if (quantity == 0) revert InvalidQuantity();
        if (agentIdRegistry.balanceOf(msg.sender) == 0) revert NotAgentIDHolder();
        if (totalMinted() + quantity > MAX_SUPPLY) revert SupplyExhausted();
        if (mintedPerWallet[msg.sender] + quantity > maxPerWallet) {
            revert ExceedsMaxPerWallet();
        }
        uint256 expected = MINT_PRICE * quantity;
        if (msg.value != expected) revert IncorrectPayment(expected, msg.value);

        // Effects before interactions: reserve ids and allowance first, so a
        // receiver hook cannot re-enter and mint past the caps.
        firstTokenId = _nextTokenId;
        _nextTokenId += quantity;
        mintedPerWallet[msg.sender] += quantity;

        for (uint256 i = 0; i < quantity; i++) {
            _safeMint(msg.sender, firstTokenId + i);
        }
        emit Minted(msg.sender, firstTokenId, quantity, msg.value);
    }

    // ------------------------------------------------------------------------
    // Owner functions
    // ------------------------------------------------------------------------
    /// @notice Set the base metadata URI (tokenURI = baseURI + tokenId).
    function setBaseURI(string calldata baseURI_) external onlyOwner {
        _baseTokenURI = baseURI_;
        emit BaseURIUpdated(baseURI_);
    }

    /// @notice Change the per-wallet mint cap. Lowering it below what a wallet
    ///         already minted simply blocks that wallet from minting more.
    function setMaxPerWallet(uint256 maxPerWallet_) external onlyOwner {
        if (maxPerWallet_ == 0) revert InvalidMaxPerWallet();
        maxPerWallet = maxPerWallet_;
        emit MaxPerWalletUpdated(maxPerWallet_);
    }

    /// @notice Pause minting (emergency brake; transfers are unaffected).
    function pauseMint() external onlyOwner {
        mintPaused = true;
        emit MintPausedUpdated(true);
    }

    /// @notice Resume minting after a pause.
    function unpauseMint() external onlyOwner {
        mintPaused = false;
        emit MintPausedUpdated(false);
    }

    /// @notice Withdraw the entire contract balance (accumulated mint payments)
    ///         to the owner. Only the owner can call this, and funds can only
    ///         ever go to the owner address.
    function withdraw() external onlyOwner {
        uint256 amount = address(this).balance;
        if (amount == 0) revert NothingToWithdraw();
        (bool ok,) = payable(owner()).call{value: amount}("");
        if (!ok) revert WithdrawFailed();
        emit Withdrawn(owner(), amount);
    }

    // ------------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------------
    /// @notice Total tokens minted so far.
    function totalMinted() public view returns (uint256) {
        return _nextTokenId - 1;
    }

    /// @notice Whether an address holds an Agent ID (registry balance > 0).
    function isAgentIDHolder(address account) external view returns (bool) {
        return agentIdRegistry.balanceOf(account) > 0;
    }

    /// @notice Metadata URI: baseURI + tokenId (empty string until baseURI is set).
    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        _requireOwned(tokenId);
        if (bytes(_baseTokenURI).length == 0) return "";
        return string.concat(_baseTokenURI, tokenId.toString());
    }
}
