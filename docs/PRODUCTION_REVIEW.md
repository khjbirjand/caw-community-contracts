# Production Review — CAW Community Contracts

**Date:** 2026-12-06 · **Scope:** `contracts/` (CawMarket + VRF juror
randomness, CawFlow, CawNameRegistry, CawSmartAccount), `test/`,
`README.md`, and the PQ dApp (`dapp/index.html`).
**Project home:** github.com/khjbirjand/caw-community-contracts
**Status after this review: still UNAUDITED and TESTNET-ONLY.** This is
an internal team review. It is **not** an external security audit and
must never be described as one.

## Team structure

The review was run through a 70-role team in 12 departments
(full roster: `docs/TEAM.md`): Executive & Product (6), Protocol &
Solidity Engineering (8), Smart Contract Security Audit (8),
Post-Quantum Cryptography (6), Frontend & UX (7), QA & Test
Engineering (7), DevOps & Release (6), Documentation (5),
Legal/Compliance & Risk (5), Community (6), Data & Research (3),
Accessibility & Localisation (3). Five specialist departments produced
independent reviews — security audit, PQ cryptography, QA/test,
frontend/UX, documentation/release — and the Release Manager
consolidated findings, applied fixes, and re-verified with QA.

## Test evidence (QA department, re-run by the coordinator after fixes)

Environment: Foundry 1.5.1-stable (`~/workspace/foundry-bin`), solc
0.8.20 (`~/.local/share/svm/0.8.20`).

```bash
cd ~/workspace/caw-upgrade
rm -rf out cache
export PATH="$HOME/workspace/foundry-bin:$PATH"
forge build   # "Compiler run successful!" (Solc 0.8.20), no errors
forge test    # 39 passed; 0 failed; 0 skipped
              #   - test/CawMarketJury.t.sol: 9/9 (original jury suite)
              #   - test/QaCoverage.t.sol:   30/30 (26 QA-added coverage
              #     tests + 4 production-review security regressions)
```

Baseline before this review was 9 tests; QA added 26 coverage tests
(CawFlow, CawNameRegistry and CawSmartAccount previously had **zero**),
which exposed 2 real bugs (BUG-QA-1, BUG-QA-2 below). After all fixes
the suite is 39/39 green from a clean build. The dApp's JavaScript was
syntax-checked (`node --check`) after its rewrite.

## Findings by severity

### Critical

| # | Finding | Status |
|---|---------|--------|
| C-1 | `CawSmartAccount` session keys could drain all ERC-20/NFT assets: the daily limit counted only native `value`, so a session key could `execute(token, 0, transfer(all))` freely. | **FIXED** — session-key contract calls now require an owner-set (target, selector) allowlist (`setSessionCallAllowed`); plain native transfers remain limit-bound. Regression test added. |
| C-2 | One reverting payee (e.g. a frozen address) locked a jury-decided escrow forever: all payouts were push-payments with `require` in loops, and the split fallback was blocked once a majority existed. | **FIXED** — all resolution/release/split payouts go through `_pay`, which falls back to a pull-payment `claimable` credit (`claimClaimable`) instead of reverting. |
| PQ-1 | dApp presented a SHA-512 hash simulation as real ML-DSA-65 key generation/signing/"verification" (verification used the private seed — not public-key verification at all). | **FIXED** — the dApp was rewritten in English with the simulation labelled at every step ("NOT ML-DSA-65", cannot be verified by anyone else, must not be used for identity or funds). |
| PQ-2 | dApp presented an XOR-with-hash demo as "ML-KEM-768 + AES-GCM" encryption resistant to harvest-now-decrypt-later; "decryption" printed stored plaintext. | **FIXED** — panel relabelled as an XOR simulation with no confidentiality; decryption now genuinely reverses the XOR instead of recalling plaintext. |
| PQ-3 | dApp invented on-chain PQ infrastructure: a `PQRegistry`, `CawProfile`, ERC-1271 "PQ fallback", PQ-signed juror votes, and function signatures that do not exist in the contracts. | **FIXED** — contracts table rewritten from the real ABIs; explicit statement that no contract verifies any PQ signature and no such contracts exist. |
| PQ-4 | dApp claimed "dual EIP-712 + ML-DSA" post signing; the code split one SHA-256 hash into two labelled halves. No EIP-712, no ML-DSA, no contract call existed. | **FIXED** — feed now shows a content hash only, with "no EIP-712 signature, no ML-DSA signature, nothing sent on-chain". |

### High

| # | Finding | Status |
|---|---------|--------|
| H-1 | `openDispute` had no deadline: a buyer could freeze release *after* the 14-day auto-release matured, indefinitely. | **FIXED** — dispute window closes at `escrowedAt + 14 days`. Regression test added. |
| H-2 | The 30-day 50/50 split could fire mid-voting on an interim tie (slow VRF draw), pre-empting a jury majority. | **FIXED** — split additionally requires the voting period to be over. Regression test added. |
| H-3 | Jury capture for dust: 1-wei minimum stake, no stake lock, per-address votes. | **PARTIALLY FIXED** — `MIN_JUROR_STAKE = 1,000` (deployment parameter), drawn jurors cannot unstake until their dispute resolves. **OPEN (governance):** stake-weighted selection and slashing are design decisions for the community; the minimum must be re-set against real escrow values before any valuable deployment. |
| H-4 | Jury eligibility was evaluated at VRF fulfilment time — anyone could stake into a known dispute's jury pool after it opened. | **FIXED** — eligibility snapshot at dispute-open: stake must meet the minimum and have been in place at/before `disputedAt` (`stakeUpdatedAt`). |
| H-5 | Unbounded jury-draw loop in the VRF callback: a large/dust-filled registry would exceed the callback gas limit and the jury would never be drawn. | **FIXED** — sampling without replacement via `keccak256(word, counter)` with a hard cap of 200 probes. |
| H-6 | `openDispute` reverted entirely if the randomness provider call reverted — buyer protection depended on VRF infrastructure. | **FIXED** — request wrapped in try/catch; the dispute and freeze always apply; `reRequestJury` (permissionless, after 1 day) retries a failed/missing draw. |
| H-7 | `CawNameRegistry.linkAccount` required no proof of name ownership: anyone could hijack any name's linked account, and the true owner could not undo it. | **FIXED** — linking requires name ownership (`linkAccountFor`, or a smart account whose `owner()` is the name owner); the owner can force-unlink (`unlinkAccountFor`). QA tests updated to the secure flow. |
| H-8 | `MockJurorRandomness.fulfill` was permissionless — catastrophic if ever wired to a live market. | **FIXED (defence in depth)** — mock moved to `test/` (never in deployment scope) and `fulfill` restricted to the mock's deployer. It remains test-only by design. |
| PQ-5 | dApp claimed key rotation / on-chain revocation enforcement ("exactly the PR 570 model") that does not exist in any contract. | **FIXED** — wording replaced: rotation/revocation is a design goal, not implemented. |
| PQ-6 | Hero/title/readiness meter presented the simulation as a live PQ system ("readiness 20% → 100%"). | **FIXED** — meter removed; status line reads "Post-quantum readiness: 0% implemented — design / simulation stage only". |
| PQ-7 | Algorithm mismatch: dApp claimed ML-DSA-65 registration while contracts/docs store an **SLH-DSA** key hash. | **FIXED** — dApp now states the contracts store only an SLH-DSA public-key hash and that ML-DSA-65 is a separate, unimplemented proposal. |
| FE-1 | Wallet button fabricated a random address and displayed it as "Connected" when no wallet existed or the request was rejected. | **FIXED** — no address is ever generated; failure shows an explicit demo-mode message. |
| FE-2 | Hero CawFlow/CawMarket buttons scrolled to hidden panels and did nothing visible. | **FIXED** — buttons activate the corresponding tab, then scroll. |
| FE-3 | CawMarket demo omitted the fee split (half burn / half stakers) and the 1% arbitration fee entirely. | **FIXED** — fee preview shows the split; the 1% jury fee is stated in the rules and in the dispute status. |
| FE-4 | dApp escrow demo had no state-machine guards (could "confirm" before buying, dispute after settlement, buy repeatedly). | **FIXED** — actions are gated by status and only valid actions render. |
| REL-1 | No Chainlink VRF deployment guide existed; setup knowledge was scattered across code comments. | **FIXED** — `docs/DEPLOYMENT.md` (subscription, funding, consumer registration, one-shot wiring, per-contract parameters, production caveats). |
| REL-2 | dApp contracts table named non-existent functions (`createListing`, `confirmDelivery`, `jurorVote`…) and pointed readers at a non-existent `deployments/sepolia.json`. | **FIXED** — real function names; the phantom file reference removed. |

### Medium

| # | Finding | Status |
|---|---------|--------|
| M-1 | `confirmReceipt` / `refundBuyer` stayed open during a dispute, letting parties bypass a forming jury verdict and deny jurors their fee. | **FIXED** — both revert while `disputed`; resolution goes through the jury/split paths only. |
| M-2 | The 50/50 split was party-only — abandoned escrows (both keys lost) locked funds forever. | **FIXED** — split is permissionless once its time conditions are met (recipients are hard-coded). |
| M-3 | Seller fee tier was read at payout time: stake-flash to 0.5% for one block, then unstake. | **FIXED** — fee tier snapshotted into the listing at `buy()`. |
| M-4 | Jury "draw" took 5 *consecutive* registry entries from `word % n` (enumerable, Sybil-block capture), contradicting the documented keccak expansion. | **FIXED** — independent sampling without replacement, as documented. |
| M-5 | VRF adapter consumed a request before delivering; a reverting consumer callback lost the randomness permanently. | **FIXED** — adapter delivers first and closes the request only after the consumer accepts the word. |
| M-6 | `CawMarket.fulfillJurors` did not verify a request binding for the listing. | **FIXED** — requires `juryRequestId[id] != 0`. |
| M-7 | Fewer than 5 drawn jurors — down to 1 — could decide an entire escrow; a 0-juror draw was final. | **FIXED** — resolution requires ≥ 3 drawn jurors (`MIN_JURORS_TO_RESOLVE`); a 0-pick draw does not count as drawn and can be re-requested. |
| M-8 | Any single guardian could reset an in-progress recovery at any time (griefing / destination swap). | **FIXED** — `startRecovery` reverts while a recovery is active. Regression test added. |
| M-9 | Jury voting is public in real time: herding, provable bribery, decisive last voter; the fee rewards agreeing, not judging. | **OPEN — design decision.** Commit–reveal voting would change the approved 7-day evidence+voting flow; needs owner/community sign-off before implementation. |
| M-10 | Just-in-time staking can harvest imminent fee rewards; reward rounding dust is stranded in both staking contracts. | **OPEN — documented.** `rewardDebt` correctly blocks claiming *past* fees; time-weighted/epoch rewards and a dust sweep are future design work. |
| M-11 / BUG-QA-2 | `CawFlow.like`/`recaw` allowed self-dealing despite the header's "no self-dealing" rule (free count inflation). | **FIXED** — self-like/self-recaw revert; QA documenting test converted to a revert test. |
| BUG-QA-1 | `CawNameRegistry.nameCost` broke its documented floor: 11–19-char names priced *below* base (19 chars = 1,953 vs floor 1,000,000), jumping back up at 20. | **FIXED** — cost is floored at base; the QA test that exposed it now passes. |
| PQ-8 | "SHA3-256" fingerprint label was computed with SHA-256; exported demo JSON typed simulated material as a real "ML-DSA-65" key. | **FIXED** — label corrected to SHA-256; export type is `DEMO-SIMULATION-NOT-ML-DSA-65`. |
| PQ-9 | Footer implied the page itself provides X25519MLKEM768 hybrid TLS. | **FIXED** — claim removed (TLS is a host/browser property, not the dApp's). |
| PQ-10 | Shor threat described as "recovering the posting key from the signature". | **FIXED** — threat table rewritten: private key derivable from an *exposed public key* by a future CRQC; ML-DSA would not protect the Ethereum account itself. |
| FE-5 | 420-char limit enforced only by `maxlength`; empty posts failed silently. | **FIXED** — explicit length/empty validation with error status. |
| FE-6 | Fee rounding could make fee + payout ≠ price; listing creation accepted empty titles and zero/negative prices; user input was injected unescaped via `innerHTML`; form labels unassociated; light-mode contrast failures; tables could overflow on mobile. | **FIXED** — `seller = price − fee`; input validation; HTML escaping; `for`/`id` labels + `aria-live` status regions + full tab ARIA; darkened light-mode accents; tables wrapped in horizontal scroll containers; `:focus-visible` styling added. |
| REL-3 | No `.gitignore` while `foundry.toml` declares `out/`/`cache/`. | **FIXED** — `.gitignore` added (`out/`, `cache/`, `broadcast/`, `.env*`, `*.key`, `*.pem`). |
| REL-4 | LICENSE (MIT) had no copyright line. | **FIXED** — `Copyright (c) 2026 khjbirjand and CAW community contributors`. |
| REL-5 | `docs/` was Persian-only and stale (no VRF anywhere; a "future CawPost" that already exists as CawFlow). Owner directed English deliverables. | **FIXED** — English primaries `docs/CAW-Upgrade-V1.md` and `docs/CAW-Benefits.md` written to the current contracts; FA files kept as supplementary with a dated superseded-in-part banner. The dApp was likewise rewritten fully in English (LTR). |

### Low / Info (summary)

- **L-1 Jury-fee rounding dust** (≤ winners−1 wei stays in the contract): **accepted & documented** — deliberately not "fixed" by changing payout arithmetic, to preserve the test-verified amounts (buyer 9,900 / juror 33 on the reference case). Revisit with a payout-accounting refactor.
- **L-2 Tiny prices escape fees** (jury fee is 0 below price 100): documented; a minimum listing price is a deployment parameter decision.
- **L-3 Evidence could be rewritten after votes were cast:** **FIXED** — evidence freezes at the first juror vote.
- **L-5/L-6 Constructor validation gaps** (zero token address, tier ordering, zero/duplicate guardians, zero new owner): **FIXED** in CawMarket, CawFlow, CawNameRegistry, CawSmartAccount.
- **L-7 Reentrancy hygiene** relied on the plain ERC-20 assumption: **FIXED** — hand-rolled `nonReentrant` guards on value-moving entry points in CawMarket, CawFlow, and `CawNameRegistry.mint`. Note: no contract verifies balance-deltas; a fee-on-transfer token must never be wired in.
- **L-9 VRF adapter deployment risks** (one-shot `setConsumer`, immutable provider, non-official VRF base): documented in `docs/DEPLOYMENT.md` §4f as a production blocker — the adapter must be re-implemented on `VRFConsumerBaseV2Plus` before production use.
- **REL-6** `SECURITY.md` added (reporting route; mock scope notes). **REL-7** `ANNOUNCEMENT.md` is an internal launch playbook with stale placeholders — **excluded from the publish tree** (publisher: do not upload it). Secrets sweep over the publish tree: clean (no keys, mnemonics, `.env`, or private addresses; only the public CAW token address and the burn address appear).

### Verified correct (no change)

Sale-fee split (2%, half burn / half stakers, staker-half redirected to
burn when nobody stakes), fee tiers 200/150/100/50 bps, 14-day
auto-release with dispute freeze, 5-juror draw excluding both parties,
7-day voting from the draw, majority-takes-all with the 1% fee paid
only to majority voters, tie/no-vote 50/50 fallback after 30 days,
double-payout prevention (state set before transfers on every terminal
path), staking reward-debt fairness for past fees, README's PQ scoping
("prepared, not active"), and all approved CawMarket terms — **all
approved terms are unchanged by every fix above**.

### Still uncovered by tests (known gaps)

Chainlink adapter end-to-end (needs a coordinator mock), partial-turnout
jury resolution after deadline, drawn juror unstaking mid-dispute
(now blocked — untested), session-key day-reset/expiry edges, 1–4-char
name prices end-to-end, fuzz/invariant testing (escrow solvency,
fee conservation) — recommended before any testnet deployment with
value.

## QA gate verdict: ✅ READY TO PUBLISH

**Ready to publish** to github.com/khjbirjand/caw-community-contracts
as what it honestly is: an **unaudited, testnet-only community
prototype** with a 39/39 green local test suite and an honestly
labelled simulation dApp. All Critical and High findings are fixed or
explicitly bounded above; the publish tree is clean (with
`ANNOUNCEMENT.md` excluded and the mocks fenced in `test/`).

**Explicitly NOT ready for:**

1. **Mainnet or real funds** — no external audit; adapter not on
   Chainlink's official base; `MIN_JUROR_STAKE` and other parameters
   are placeholders; commit–reveal jury voting (M-9) undecided.
2. **Testnet deployment with value** — until the VRF adapter is
   deployed and a full dispute completes end-to-end on Sepolia
   (checklist in `docs/DEPLOYMENT.md` §6).
3. **Any "post-quantum" marketing claim** — PQ protection is 0%
   implemented; the only honest claim today is a stored SLH-DSA key
   hash and a design direction.
