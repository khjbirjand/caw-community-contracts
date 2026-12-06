# CAW Upgrade V1 — Protocol + Secure Identity (English primary)

Date: 2026-12-05, updated 2026-12-06 — Status: prototype. **Not audited,
not deployed to mainnet.** Testnet only.
(The original Persian note is `CAW-Upgrade-V1-FA.md`, kept as a
supplementary version; this English document is the current primary and
reflects the contracts as they now stand, including the Chainlink VRF
jury redesign and the December 2026 production review fixes.)

CAW token (never modified): `0xf3b9569F82B18aEf890De263B84189bd33EBe452`

## Problem 1: the protocol was never built

On Ethereum mainnet only the CAW token itself is live; the manifesto's
second phase — a Decentralised Social Clearing House — was specified
but never shipped as working contracts. This repository implements the
minimum usable protocol:

1. **CawNameRegistry** — unique usernames (lowercase a–z, 0–9) minted
   by burning CAW (sent to the dead address, because CAW has no burn
   function). Shorter names cost more, per the manifesto; the price
   formula has a hard floor at the base price (fixed in the production
   review, see `PRODUCTION_REVIEW.md`).
2. **CawFlow** — social actions: posting costs CAW (fee shared pro-rata
   by stakers, or burned while nobody stakes); liking is a tip paid
   directly to the author; reCAWing pays the author. Self-likes and
   self-reCAWs are rejected — no self-dealing, no wash volume.
3. **CawMarket** — escrow marketplace with staker-jury dispute
   resolution; juries are drawn by verifiable randomness (Chainlink
   VRF), never from blockhash. See `README.md` for the full terms.

## Problem 2: identity as a single point of failure

The original manifesto model gave whoever holds the username NFT full
control of the account, its CAW balance and its messages. One lost key
meant losing everything, with no recovery.

### The V1 fix: three separated layers

| Layer | What it is | If lost/stolen |
|---|---|---|
| Name (NFT label) | Public label + pointer to an account | No funds move; transferring the name automatically severs the name↔account link |
| Smart account | Holds CAW and executes actions | Recoverable via guardians |
| Keys | Owner key + limited session keys + guardians | Each key is independently replaceable |

Pure ERC-6551 is deliberately **not** used: in 6551, transferring the
NFT transfers every asset inside its account — exactly the old single
point of failure.

Name↔account linking requires proof of name ownership (production
review fix): the name owner links an account directly
(`linkAccountFor`), or an account whose `owner()` is the name owner
links itself (`linkAccount`). The name owner can force-unlink at any
time.

### Recovery (CawSmartAccount)

- 3 guardians, threshold 2-of-3.
- Starting a recovery opens a 7-day timelock; the real owner can cancel
  during the window. A recovery already in progress cannot be reset by
  a single guardian (production review fix).
- After 7 days without cancellation, the owner key rotates; the name
  and the balance stay where they are.

### Session keys

- Daily spending limit + expiry. Plain native-currency transfers are
  allowed within the limit.
- Contract calls additionally require an explicit owner-set allowlist
  entry for the (target, function selector) pair — a stolen session key
  can no longer drain the account's tokens through arbitrary calls
  (production review fix).
- Revocable by the owner at any time.

### Post-quantum slot (prepared, not active)

- The account stores a hash of the owner's SLH-DSA (SPHINCS+, FIPS 205)
  public key (`pqKeyHash`) from day one.
- **No contract in this repository verifies any post-quantum
  signature.** In a future version, recovery could require a PQ
  signature plus guardian approval (two factors from two different
  families). Today, on-chain authorisation is ordinary Ethereum
  (secp256k1) only.

## Decentralisation rules (from the CAW manifesto)

- No admin keys, no central owner, no upgradeable proxies in final
  deployments.
- After deployment and public community review on GitHub, the deployer
  renounces any keys.
- The CAW token contract is never modified.

## Files in this version

- `contracts/CawNameRegistry.sol` — name registry + safe name↔account link
- `contracts/CawSmartAccount.sol` — smart account with guardians, timelock, session keys, `pqKeyHash`
- `contracts/CawFlow.sol` — social actions (post / like-as-tip / reCAW / staking)
- `contracts/CawMarket.sol` — escrow marketplace + VRF staker jury
- `contracts/IJurorRandomness.sol`, `contracts/ChainlinkVRFJurorRandomness.sol` — jury randomness

## Next steps

1. Community review and Sepolia testnet deployment (see `DEPLOYMENT.md`).
2. Full ERC-4337 EntryPoint integration and UserOperation testing.
3. Independent external audit before any mainnet deployment.
