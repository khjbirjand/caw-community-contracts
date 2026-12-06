# Real CAW Benefits — Real Asset Circulation (English primary)

Date: 2026-12-05, updated 2026-12-06. Fixed principle: **the CAW
token's behaviour never changes**; benefits are built with separate,
optional contracts. Volume comes only from real use — real people,
real purchases, real transfers. No manufactured volume, no circular
transactions. (The original Persian note is `CAW-Benefits-FA.md`.)

## Main benefit (built): escrow marketplace — CawMarket

- The real-world problem: buying from a stranger with crypto is scary —
  what if you send the money and the goods never arrive?
- The fix: the contract holds the CAW until the buyer confirms
  delivery. The seller cannot run away with it, and the buyer cannot
  take the goods without paying.
- Every sale is at least 2 real CAW transfers (buyer → escrow,
  escrow → seller) plus the fee split.
- Sale fee 2% (tiered down to 0.5% for larger stakers, snapshotted at
  purchase time): half is shared by stakers, half is burned — supply
  shrinks without printing new money (CAW cannot be minted).
- Disputes: a jury of 5 stakers drawn by verifiable randomness
  (Chainlink VRF) decides by majority; jurors who vote with the
  majority share a 1% arbitration fee. A silent buyer means the seller
  is paid automatically after 14 days; a tie or no-show falls back to a
  50/50 split after 30 days. Funds are never locked forever.

## Holding benefit (a reason to keep, not dump)

- The more you stake, the lower your selling fee: 2% base, tiered down
  to 0.5%.
- Stakers earn a pro-rata share of every marketplace fee — income from
  other people's real trades, not from inflation.

## The cycle this creates

Buyers acquire CAW to buy more cheaply and safely → sellers receive
CAW and stake it for lower fees → staking means locked CAW and holding
demand → more sales mean more staker rewards → more people join.

## Next benefits (in order)

1. **CawFlow (built):** posts, likes-as-tips, reCAWs — daily
   micro-payments between users.
2. **Subscriptions and paid content:** unlock creator content with CAW;
   monthly renewals create recurring transactions.
3. **Usernames:** minting a name burns CAW (the manifesto's own rule) —
   one-way demand and shrinking supply.
4. **A ready-made payment gateway for external sites:** any outside
   shop that accepts CAW creates circulation beyond this ecosystem.

## Honest warnings

- Ethereum L1 gas is expensive; for micro-payments the rollout is
  Sepolia testnet first, then an L1/L2 decision based on real gas
  numbers.
- None of these contracts is audited. Before real money: compile,
  test, public community review on GitHub, independent audit.
