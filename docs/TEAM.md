# CAW Community Project — Production Team Roster

A 70-role professional team structure covering every specialty required to take the
CAW community contracts (CawFlow / CawMarket) and the post-quantum dApp from prototype
to a production-grade release. Roles are functions, not real people; one contributor
may hold several roles, but every role has a named owner function and a department
lead accountable for its sign-off.

**Project home:** github.com/khjbirjand/caw-community-contracts
**Status of the project these roles serve:** unaudited, testnet-only community prototype.
The CAW token itself is never modified by this team.

---

## Department 1 — Executive & Product (6)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 1 | Product Owner | Protocol product strategy | Final scope decisions, release gate chair |
| 2 | Technical Program Manager | Cross-department delivery | Milestones, dependencies, review scheduling |
| 3 | Product Manager — Marketplace | Escrow marketplace flows | CawMarket feature specs and acceptance criteria |
| 4 | Product Manager — Social Protocol | CawFlow social actions | CawFlow feature specs and action economics |
| 5 | Ecosystem Strategist | CAW community alignment | Fit with the CAW manifesto and community projects |
| 6 | Release Manager | Go / no-go decisions | QA gate verdict, release checklist sign-off |

## Department 2 — Protocol & Solidity Engineering (8)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 7 | Lead Protocol Architect | System design | Contract architecture, upgrade-free design |
| 8 | Senior Solidity Engineer — Marketplace | CawMarket | Escrow, fees, release and dispute logic |
| 9 | Senior Solidity Engineer — Social | CawFlow | Posts, likes-as-tips, follows, action fees |
| 10 | Solidity Engineer — Identity | CawNameRegistry / CawSmartAccount | Name NFTs, account abstraction behaviour |
| 11 | Solidity Engineer — Integrations | Chainlink VRF | IJurorRandomness, VRF adapter, consumer wiring |
| 12 | Solidity Engineer — Tokenomics | Fee & burn mechanics | Staker rewards, burn accounting, fee tiers |
| 13 | Smart Contract Developer — Tooling | Foundry | Build config, scripts, local test harness |
| 14 | Gas Optimisation Engineer | EVM performance | Gas profiling, storage layout, batching |

## Department 3 — Smart Contract Security Audit (8)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 15 | Lead Security Auditor | Audit methodology | Internal audit plan and findings sign-off |
| 16 | Security Auditor — Access Control | Permissions & roles | Owner/admin surfaces, one-shot wiring checks |
| 17 | Security Auditor — Value Flow | Funds safety | Reentrancy, payout paths, double-spend of escrow |
| 18 | Security Auditor — Dispute Systems | Jury & arbitration logic | Jury selection, voting, fallback edge cases |
| 19 | Security Auditor — Randomness | VRF trust model | Coordinator trust, fulfillment binding, spoofing |
| 20 | Security Auditor — Arithmetic | Integer & rounding safety | Fee splits, tier boundaries, dust accounting |
| 21 | Fuzz & Invariant Engineer | Property-based testing | Invariant design: escrow solvency, fee conservation |
| 22 | External Audit Liaison | Independent review prep | Audit package, scope doc, finding tracker |

## Department 4 — Post-Quantum Cryptography (6)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 23 | Lead PQ Cryptographer | NIST PQ standards | Algorithm selection: ML-DSA-65, ML-KEM-768 |
| 24 | PQ Signature Engineer | ML-DSA integration | Browser key generation, sign/verify flows |
| 25 | PQ Key-Exchange Engineer | ML-KEM integration | Encapsulated DM key exchange design |
| 26 | Cryptography Reviewer | Claims accuracy | Every PQ claim in UI/docs verified against reality |
| 27 | Hybrid Signature Architect | EIP-712 + PQ dual signing | Dual-signature format, hash anchoring design |
| 28 | Quantum Threat Analyst | Threat modelling | Harvest-now-decrypt-later analysis, migration timing |

## Department 5 — Frontend & UX (7)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 29 | Lead Frontend Engineer | dApp architecture | Single-file dApp structure and build |
| 30 | Frontend Engineer — Wallet | Web3 UX | Wallet connect, EIP-712 signing flows |
| 31 | Frontend Engineer — Crypto UI | In-browser PQ demos | ML-DSA / ML-KEM interactive demos |
| 32 | UX Designer | User journeys | Marketplace and social flows, dispute UX |
| 33 | UI Designer | Visual system | Layout, typography, component consistency |
| 34 | Frontend Code Reviewer | JS correctness | Demo logic review, error handling, dead code |
| 35 | Web Performance Engineer | Page performance | Bundle weight, load behaviour, mobile rendering |

## Department 6 — QA & Test Engineering (7)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 36 | QA Lead | Test strategy | Coverage targets, QA gate evidence |
| 37 | Smart Contract Test Engineer | Foundry unit tests | Contract test suites and maintenance |
| 38 | Test Engineer — Dispute Flows | Scenario testing | End-to-end dispute, jury and fallback scenarios |
| 39 | Test Engineer — Marketplace Flows | Scenario testing | Purchase, release, refund happy/sad paths |
| 40 | Frontend QA Engineer | UI testing | dApp flows, cross-browser checks |
| 41 | Test Automation Engineer | CI pipelines | Automated build+test on every change |
| 42 | Exploratory Tester | Edge-case hunting | Unscripted abuse and boundary testing |

## Department 7 — DevOps & Release Engineering (6)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 43 | DevOps Lead | Delivery infrastructure | Environments, deployment pipeline design |
| 44 | Release Engineer | Versioning & tagging | Release tags, changelogs, artefact integrity |
| 45 | Smart Contract Deployment Engineer | Testnet deployment | Deploy scripts, verification, address registry |
| 46 | Infrastructure Engineer | RPC & services | Node/RPC configuration, monitoring |
| 47 | Repository Maintainer | GitHub hygiene | Branch protection, repo structure, .gitignore |
| 48 | Build Engineer | Reproducible builds | Pinned compiler/toolchain, clean-build checks |

## Department 8 — Documentation & Technical Writing (5)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 49 | Documentation Lead | Docs architecture | docs/ structure and completeness |
| 50 | Technical Writer — Protocol | Contract documentation | README, contract behaviour docs |
| 51 | Technical Writer — Guides | How-to content | Deployment and VRF-setup guides |
| 52 | API/Interface Documenter | Developer reference | Interface docs (IJurorRandomness etc.) |
| 53 | Changelog & Release Notes Editor | Release communication | Accurate, non-hype release notes |

## Department 9 — Legal, Compliance & Risk (5)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 54 | Legal Reviewer — Protocol | Terms & liability | Disclaimers, unaudited-status wording |
| 55 | Compliance Reviewer | Marketplace risk | Escrow/arbitration claims vs. legal reality |
| 56 | Risk Manager | Project risk register | Mainnet blocker list, residual risk sign-off |
| 57 | Licensing Reviewer | Open-source licences | LICENSE consistency, third-party attributions |
| 58 | Security Disclosure Coordinator | Responsible disclosure | Vulnerability intake process for the repo |

## Department 10 — Community, Support & Growth (6)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 59 | Community Manager | CAW community channels | Announcements, feedback intake |
| 60 | Developer Relations Engineer | External developers | Review invitations, contributor onboarding |
| 61 | Community Review Coordinator | Peer review process | Tracking external reviews and responses |
| 62 | Support Engineer | User issue triage | Repro steps, issue quality |
| 63 | Content Editor — Announcements | Public communications | Accuracy of public posts, no overclaiming |
| 64 | Feedback Analyst | User research | Synthesising reviewer/holder feedback |

## Department 11 — Data, Analytics & Research (3)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 65 | Protocol Economist | Incentive analysis | Fee/staking parameter sanity checks |
| 66 | On-chain Data Analyst | Usage metrics | Testnet activity and cost measurements |
| 67 | Research Analyst — PQ Ecosystem | Competitive research | PQ adoption benchmarks (e.g. hybrid TLS, PQ chains) |

## Department 12 — Accessibility & Localisation (3)

| # | Role | Specialty | Accountable for |
|---|------|-----------|-----------------|
| 68 | Accessibility Specialist | WCAG compliance | Labels, contrast, keyboard flows in the dApp |
| 69 | Localisation Lead — English | Language consistency | All deliverables in clear, consistent English |
| 70 | Localisation Reviewer — Persian | Supplementary editions | Persian docs kept in sync as secondary versions |

---

## How the team runs a production review

1. Each department reviews its scope and files findings by severity
   (Critical / High / Medium / Low / Info).
2. Fixable findings are fixed by the owning department and re-verified by QA.
3. The Release Manager consolidates everything into
   `docs/PRODUCTION_REVIEW.md` and issues the QA gate verdict.
4. Nothing is labelled "audited": an internal team review is not an external
   security audit, and the project keeps its unaudited, testnet-only status
   until an independent audit and a real testnet deployment exist.
