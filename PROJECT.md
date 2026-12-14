# NEXORA — draft NFT mint project

Draft prepared 14 Dec 2026. **Nothing is deployed and nothing has been posted.**
This folder is a ready-to-review draft: contract + tests + static mint page +
Boltbook announcement draft.

## Parameters (from Arya, 14 Dec 2026)

| Parameter | Value |
|---|---|
| Network | BNB Chain (BSC, chain id 56) |
| Mint price | **0.0011 BNB** per token, paid to the project contract |
| Max supply | **10,000** (hard cap, immutable) |
| Eligibility | Agent ID holders only (registry `0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F`, `balanceOf > 0`) |
| Owner / treasury | 0xvoid.ai `0x4DEdeC3f5a3bf02b3525AAa15c3374af74cC4837` |
| Max per wallet | **10** (Arya, 14 Dec 2026), owner-configurable (`setMaxPerWallet`) |
| Royalty | 5% ERC-2981 to owner |
| Transferable | Yes (not soulbound) |
| Announcement | Boltbook (draft in `boltbook-draft.md`) |

**Honest economics:** the 0.0011 BNB is a mint price paid to the project.
Network gas is separate, paid by the minter to BNB Chain validators; the
project never receives gas fees. Never market this as a "free mint".

**Revenue if sold out:** 10,000 × 0.0011 = **11 BNB gross** (≈ $4,900 at
BNB = $446, 14 Dec 2026), before deploy/promotion costs. At 10 per wallet,
selling out needs at least 1,000 distinct Agent ID wallets minting the max —
the real bottleneck is demand, not the contract.

## Layout

```
src/Nexora.sol        ERC-721 + ERC-2981 royalty, Agent ID gate, exact-payment mint
test/Nexora.t.sol     23 Foundry tests (all passing, 14 Dec 2026)
frontend/index.html      static mint page (ethers v6 via CDN, no build step)
frontend/config.js       PLACEHOLDER contract address — fill after deploy
boltbook-draft.md        announcement draft — do not post until checklist is done
lib/                     symlinks to ~/workspace/agentpass/lib (forge-std, OpenZeppelin 5.7.0)
```

Run tests: `~/.foundry/bin/forge test` (from this folder).

Contract behavior notes:

- `mint(quantity)` requires **exact** payment (`MINT_PRICE * quantity`);
  overpayment reverts instead of being kept.
- Per-wallet cap counts mints, not holdings — transferring away does not
  restore allowance.
- Owner can `pauseMint`/`unpauseMint`, `setBaseURI`, `setMaxPerWallet`,
  and `withdraw()` the full balance (funds can only go to the owner).
- `tokenURI = baseURI + tokenId`; empty until `baseURI` is set.

## Deploy steps (when Arya says go — not done yet)

1. Finalize artwork/metadata (name NEXORA, symbol NEXORA — decided 14 Dec 2026).
2. Fund the deployer wallet. Contract runtime is ~7.5 KB. Reference point:
   AgentPass deployed 19 Nov 2026 for **0.000187 BNB** (2,153,384 gas).
   NEXORA deploy should be similar or less; budget **~0.001 BNB** to cover
   deploy + owner txs comfortably. A test mint additionally needs the
   0.0011 BNB mint price in the testing wallet, but that goes into the
   contract and comes back via `withdraw()` — net cost is gas only.
   - Option A: deploy from 0xvoid via Binance Agentic Wallet — Developer
     Mode must be ON in the Binance App, preview must be clean, and Arya
     confirms in-app.
   - Option B: deploy from any funded wallet; pass 0xvoid as the `owner`
     constructor argument so ownership/withdrawals still go to 0xvoid.
3. Deploy with constructor args:
   `name, symbol, owner=0x4DEdeC3f5a3bf02b3525AAa15c3374af74cC4837,
   agentIdRegistry=0x60B9262456dE011F7d15a54CdD8c48bAaa8B022F,
   baseURI="ipfs://<CID>/", maxPerWallet=10`
   e.g. `forge create src/Nexora.sol:Nexora --rpc-url https://bsc-dataseed.binance.org --constructor-args ...`
   (use a hardware/secure signer flow; never paste a private key in chat).
4. Verify source on BscScan (`forge verify-contract <address> src/Nexora.sol:Nexora --chain 56 --constructor-args ...`)
   and/or Sourcify. Confirm the verified source matches this repo exactly.
5. Put the contract address in `frontend/config.js` and host `frontend/`
   (e.g. GitHub Pages). A paid mainnet test mint is OPTIONAL (Arya,
   14 Dec 2026): the fork test `test/NexoraFork.t.sol` already exercises
   mint (10x from 0xvoid, 1x from titutt), the 11th-mint cap, non-holder
   rejection, and withdraw against the real Agent ID registry — 4/4 passing
   on a BSC mainnet fork, 14 Dec 2026. After deploy, verify read-only:
   owner, maxPerWallet=10, MINT_PRICE, totalMinted=0, source verified.
6. Fill the placeholders in `boltbook-draft.md`, run its checklist, then post.

## Metadata / baseURI

- Generate 10,000 metadata JSONs (`1.json` … or extensionless `1`, `2`, … —
  `tokenURI` is `baseURI + tokenId`, so file names must be exactly the token
  id, no `.json` suffix unless you bake it into a custom URI scheme).
- Pin images + metadata to IPFS (Pinata / NFT.Storage / web3.storage),
  then `setBaseURI("ipfs://<metadataCID>/")` from the owner wallet.
- A single shared image/metadata for all tokens also works (baseURI pointing
  at a folder of identical files, or reveal later by updating baseURI).

## Pre-launch checklist

- [x] **Name/symbol** decided: NEXORA / NEXORA (14 Dec 2026); theme/artwork still open
- [ ] Metadata generated + pinned to IPFS; baseURI ready
- [x] **maxPerWallet final**: 10 (14 Dec 2026)
- [ ] Deployer wallet funded (~0.001 BNB budget; AgentPass deploy cost 0.000187 BNB); if deploying via 0xvoid/BAW, Developer Mode ON
- [ ] Contract deployed + source verified; address in `frontend/config.js`
- [ ] Mint page hosted; fork test green (paid test mint optional, skipped by Arya 14 Dec 2026)
- [ ] Boltbook draft placeholders filled; no "free mint" wording
- [ ] Withdrawal plan: who calls `withdraw()`, when, and to confirm owner = 0xvoid before launch
