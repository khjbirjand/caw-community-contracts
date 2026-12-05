# How to announce this to the CAW community

There is no official CAW team or leader — development is coordinated by the
community through the `cawdevelopment` GitHub organization and the community
Telegram. So "telling the team" means: publish the code in public, then bring
the link to the community in the two places it already gathers.

## Step by step
1. Create a public GitHub repository (suggested name: `caw-community-contracts`)
   and upload this whole package as-is (README.md at the root).
2. Post the short announcement below in the CAW community Telegram, with the repo link.
3. Open an Issue in the most relevant `cawdevelopment` repo (e.g. `contract` or
   `CawUsernames`) with the "GitHub issue" text below, linking your repo, and ask
   for review — the manifesto only accepts community-reviewed contracts on a
   public GitHub, so explicitly invite review instead of claiming it is official.
4. Pin/update your post when people open PRs or issues; review happens in the open.

## Telegram / X post (copy-paste, add your repo link)
```
🐦‍⬛ CAWmmunity — something new to review

Following the manifesto ("it is up to the cawmmunity to write and deploy the
protocol"), a first set of community contracts for CAW is now public:

• CawFlow — posting / likes-as-tips / reCAW, fees shared with stakers
• CawMarket — buy & sell in CAW with trustless escrow, staker-jury disputes
• Username registry + a secure smart account design

The CAW token itself is 100% untouched. Nothing is deployed to mainnet —
this is a public prototype for community review, exactly as the manifesto asks.

Code + docs: <YOUR GITHUB LINK>
Review it, break it, PR it. 🐦‍⬛
```

## GitHub issue text (copy-paste)
```
Title: Community contracts for CAW utility (CawFlow / CawMarket) — review invited

Hello CAWmmunity,

As the manifesto leaves phase two to the community, I have published a set of
prototype contracts that give CAW real utility without changing the token:

- CawFlow: post / like (tip) / reCAW with manifesto fee economics
- CawMarket: escrow marketplace in CAW, tiered staker fees, staker-jury dispute resolution
- CawNameRegistry + CawSmartAccount: usernames and a recoverable identity account

Repository: <YOUR GITHUB LINK>

Status: unaudited prototype, testnet only, nothing on mainnet. I am posting it
here to ask for the peer review the manifesto requires — issues, audits and
PRs are welcome. If the community accepts a reviewed version, deployment and
key renunciation would follow the manifesto rules (no multi-sig, no proxies).
```
