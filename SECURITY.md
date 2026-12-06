# Security Policy

## Status

These contracts are an **unaudited, testnet-only community prototype**.
They have had an internal production-stage team review
(`docs/PRODUCTION_REVIEW.md`) — that is **not** an external security
audit, and no contract in this repository should be used on mainnet or
with real funds.

## Reporting a vulnerability

If you find a security problem, please do **not** open a public GitHub
issue with exploit details first. Instead:

1. Open a GitHub issue titled "Security: request for private contact"
   with no technical details, **or** contact the repository owner
   (@khjbirjand) through GitHub.
2. You will be given a private channel for the full report.
3. Please include: affected contract and function, impact, and a
   proof-of-concept against a local fork/test deployment if possible.

There is no bug bounty at this stage; the honest reward is public
credit in the review log once a fix is merged.

## Scope notes

- `test/MockJurorRandomness.sol` and `test/MockCAW.sol` are test-only.
  Reports that they are insecure *as production contracts* are out of
  scope — they must simply never be deployed; reports that they could
  be mistaken for production code are welcome.
- The CAW token contract itself is not part of this repository and is
  never modified by this project.
