# CAW Community Contracts

A set of open, community-built smart contracts that give the CAW token
(A Hunters Dream, ERC-20 on Ethereum) **real everyday utility** — without
changing the CAW token itself in any way.

CAW token contract (untouched, as always):
`0xf3b9569F82B18aEf890De263B84189bd33EBe452`

> **Status: prototype.** These contracts have NOT been audited and have NOT
> been deployed to mainnet. Use them on Sepolia testnet only, review the
> code, open issues and pull requests. Per the CAW manifesto, only a
> contract reviewed and accepted by the cawmmunity on a public GitHub is
> acceptable — that review starts here.
>
> **Project home:** this work lives under
> [github.com/khjbirjand/caw-community-contracts](https://github.com/khjbirjand/caw-community-contracts).
>
> **Update — juror randomness (December 2026):** `CawMarket` dispute
> juries are no longer drawn from blockhash (which block producers could
> influence). Juror selection now requests a verifiable random word
> through an `IJurorRandomness` provider — a Chainlink VRF v2.5 adapter
> (`contracts/ChainlinkVRFJurorRandomness.sol`) for production and a
> clearly-labelled mock for local tests only — and the 7-day voting
> period runs from the moment the jury is drawn. All sale/dispute terms
> are unchanged. The contracts remain **unaudited and testnet-only**;
> the VRF adapter has not been deployed anywhere and a real deployment
> still needs a funded Chainlink subscription (see Known limitations).

## Why

CAW today is a token and a manifesto. The manifesto's second phase — a
Decentralized Social Clearing House built by the community — was specified
but never shipped as working contracts. This repository implements that
specification so CAW can circulate through **real use by real people**:
posting, tipping, trading and staking, instead of only exchange trading.

## What's inside

| Contract | What it does |
|---|---|
| `contracts/CawFlow.sol` | Social actions from the manifesto: posting a CAW costs CAW and the fee is shared by all stakers; liking is a tip paid directly to the author; reCAWing pays the author. |
| `contracts/CawMarket.sol` | A marketplace with trustless escrow: the contract holds the buyer's CAW until delivery is confirmed. 2% seller fee (tiered down to 0.5% for stakers), half to stakers, half burned. Silent buyer = auto-release after 14 days. Disputes are decided by a jury of 5 stakers drawn by verifiable randomness (VRF), majority wins the full amount; jurors are paid 1% split among majority voters. Tie/no-show falls back to a 50/50 split after 30 days. |
| `contracts/IJurorRandomness.sol` | The randomness abstraction for jury draws: jurors are never derived from blockhash/prevrandao/timestamp. |
| `contracts/ChainlinkVRFJurorRandomness.sol` | Production jury-randomness adapter for Chainlink VRF v2.5 (subscription-funded). Not deployed yet. |
| `test/MockJurorRandomness.sol` | TEST ONLY local randomness provider for unit tests (kept in `test/` on purpose, never in a deployment script). Provides no real randomness — never use on a live network. |
| `contracts/CawNameRegistry.sol` | Username registration per the manifesto: burn CAW to mint a unique lowercase username; shorter names cost more. The name is only a label — it never holds funds. |
| `contracts/CawSmartAccount.sol` | A secure identity account (ERC-4337 direction): funds are controlled by keys, not by the username NFT. 2-of-3 guardian recovery with a 7-day timelock, limited session keys for daily actions, and a stored SLH-DSA (post-quantum) public-key hash ready for a future upgrade. |

Supporting documents are in `docs/` — start with `docs/PRODUCTION_REVIEW.md` (the production-stage team review and its QA gate verdict), `docs/DEPLOYMENT.md` (deployment incl. Chainlink VRF setup) and `docs/TEAM.md` (the 70-role review team). The two `*-FA.md` files are the original Persian design notes, kept as supplementary versions.

## Design rules (from the manifesto)

- The CAW token contract is never modified.
- No admin keys, no upgradeable proxies, no multi-sig control in final deployments.
- After community review and deployment, the deployer renounces any keys.
- No fake volume: every function moves CAW only for a real action between real users.

## Known limitations — read before using

- Compiled locally with Foundry (solc 0.8.20) and covered by a local unit-test suite (39 tests across `test/CawMarketJury.t.sol` and `test/QaCoverage.t.sol` — run `forge test`). A production-stage internal team review (December 2026) found and fixed a series of Critical/High issues in these contracts — see `docs/PRODUCTION_REVIEW.md`. An internal review is NOT an external audit; the contracts are still NOT audited. Expect further review to find more issues. That is the point of publishing.
- Juror selection in `CawMarket` no longer uses blockhash: it requests a verifiable random word via `IJurorRandomness`. The Chainlink VRF v2.5 adapter is written but NOT deployed; a production deployment still needs a Chainlink VRF subscription on the target network funded with LINK, this adapter registered as a consumer, and the network's coordinator address + key hash. The mock provider is for local tests only and provides no real randomness.
- The Chainlink adapter in this repo speaks to the coordinator through a minimal local interface; before any production use it must be re-implemented on Chainlink's official `VRFConsumerBaseV2Plus` and its request/extraArgs encoding re-verified against the target network's coordinator (see `docs/DEPLOYMENT.md`).
- Jury integrity parameters are deployment decisions that are NOT final: the minimum juror stake (`MIN_JUROR_STAKE`, currently 1,000 CAW base units in code) must be set against real escrow values, jury voting is currently public (a commit-reveal scheme is an open design item needing community sign-off), and drawn jurors' stakes are locked only while their dispute is unresolved.
- Post-quantum verification is prepared (key hash stored) but not yet active on-chain.
- Ethereum L1 gas makes micro-payments expensive; a testnet-first rollout and an L1/L2 decision with real gas numbers are still open.

## How to try it (Sepolia)

1. Get Sepolia ETH from a faucet and test CAW (or deploy a mock ERC-20).
2. Compile with Solidity `^0.8.20` (Remix, Foundry or Hardhat all work).
3. Deploy following `docs/DEPLOYMENT.md`. `CawMarket` needs a juror-randomness provider: for local tests deploy `test/MockJurorRandomness.sol`, pass its address to the `CawMarket` constructor, then call `setConsumer(<market address>)` on the mock once. For a real network use `ChainlinkVRFJurorRandomness` with a funded VRF subscription instead of the mock — never deploy the mock on a live network.
4. Approve the contract to spend CAW, then stake, post, list, buy and test the dispute flow with a second wallet.

## Contributing

Fork it, test it, break it, open a PR. Review, issues and improvements from
the cawmmunity are exactly how the manifesto says this should be built.
Found a security problem? Read `SECURITY.md` before opening a public issue.

## License

MIT — see `LICENSE`.
