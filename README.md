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
| `contracts/CawMarket.sol` | A marketplace with trustless escrow: the contract holds the buyer's CAW until delivery is confirmed. 2% seller fee (tiered down to 0.5% for stakers), half to stakers, half burned. Silent buyer = auto-release after 14 days. Disputes are decided by a jury of 5 randomly drawn stakers, majority wins the full amount; jurors are paid 1% split among majority voters. Tie/no-show falls back to a 50/50 split after 30 days. |
| `contracts/CawNameRegistry.sol` | Username registration per the manifesto: burn CAW to mint a unique lowercase username; shorter names cost more. The name is only a label — it never holds funds. |
| `contracts/CawSmartAccount.sol` | A secure identity account (ERC-4337 direction): funds are controlled by keys, not by the username NFT. 2-of-3 guardian recovery with a 7-day timelock, limited session keys for daily actions, and a stored SLH-DSA (post-quantum) public-key hash ready for a future upgrade. |

Supporting documents are in `docs/` (design notes and the benefits model).

## Design rules (from the manifesto)

- The CAW token contract is never modified.
- No admin keys, no upgradeable proxies, no multi-sig control in final deployments.
- After community review and deployment, the deployer renounces any keys.
- No fake volume: every function moves CAW only for a real action between real users.

## Known limitations — read before using

- Not compiled/audited yet; expect review to find issues. That is the point of publishing.
- Juror selection in `CawMarket` uses blockhash randomness (prototype only) — production needs a VRF.
- Post-quantum verification is prepared (key hash stored) but not yet active on-chain.
- Ethereum L1 gas makes micro-payments expensive; a testnet-first rollout and an L1/L2 decision with real gas numbers are still open.

## How to try it (Sepolia)

1. Get Sepolia ETH from a faucet and test CAW (or deploy a mock ERC-20).
2. Compile with Solidity `^0.8.20` (Remix, Foundry or Hardhat all work).
3. Deploy `CawFlow` / `CawMarket` with the CAW address and your chosen fee/tier parameters.
4. Approve the contract to spend CAW, then stake, post, list, buy and test the dispute flow with a second wallet.

## Contributing

Fork it, test it, break it, open a PR. Review, issues and improvements from
the cawmmunity are exactly how the manifesto says this should be built.

## License

MIT — see `LICENSE`.
