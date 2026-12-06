# Deployment Guide — CAW Community Contracts

**Status: testnet only.** Nothing in this repository has been deployed
to mainnet, and the contracts are **not audited**. This guide targets
Sepolia. Do not deploy to mainnet from this guide.

Toolchain: Foundry, solc 0.8.20 (`foundry.toml` pins `src = contracts`,
`test = test`). Verify everything compiles and passes before deploying:

```bash
forge build
forge test   # expect: 39 passed, 0 failed
```

You need: the CAW token address on the target network (on Sepolia,
deploy `test/MockCAW.sol` for local-style testing — **test only, never
deploy it on a live network as "CAW"**), and a deployer wallet funded
with the network's gas token.

## 1. CawFlow

```
CawFlow(caw, postFee, recawFee)
```

- `postFee` / `recawFee`: CAW base units charged per post / reCAW.

## 2. CawNameRegistry

```
CawNameRegistry(caw)
```

No further parameters. Name prices follow the manifesto shape with a
hard floor at the base price (1,000,000 base units).

## 3. CawSmartAccount (per user)

```
CawSmartAccount(owner, pqKeyHash, [guardian1, guardian2, guardian3])
```

- `pqKeyHash`: hash of the owner's SLH-DSA public key (stored only;
  no PQ signature is verified on-chain in this version).
- Guardians must be three distinct, non-zero addresses, none of them
  the owner — the constructor enforces this.

## 4. CawMarket + jury randomness (Chainlink VRF)

`CawMarket` needs an `IJurorRandomness` provider address at
construction, and the provider needs the market address back — so
deployment is a two-step wiring.

### 4a. Create and fund a Chainlink VRF v2.5 subscription

1. Go to [vrf.chain.link](https://vrf.chain.link), select the target
   network (e.g. Sepolia), and create a subscription.
2. Fund it with LINK (or the native gas token if you will use native
   payment — this adapter is coded for LINK payment,
   `nativePayment = false`).
3. Note the **subscription ID**, the network's **coordinator address**,
   and the **key hash** (gas lane) for your callback gas needs. Use the
   values published by Chainlink for the exact network — do not copy
   values from another network.

### 4b. Deploy the adapter

```
ChainlinkVRFJurorRandomness(coordinator, subscriptionId, keyHash)
```

### 4c. Register the adapter as a subscription consumer

In the VRF dashboard, add the adapter's address as a consumer of your
subscription. Without this step every randomness request will fail —
note that `CawMarket.openDispute` still opens the dispute in that case
(the freeze never depends on the provider), and the draw can be
re-requested later with `reRequestJury` once the wiring is fixed.

### 4d. Deploy CawMarket and wire the consumer (one-shot)

```
CawMarket(caw, tier1, tier2, tier3, adapterAddress)
adapter.setConsumer(marketAddress)   // exactly once, from the deployer
```

- Tiers are staking thresholds (CAW base units) for the seller-fee
  tiers 1.5% / 1.0% / 0.5%; the constructor requires
  `0 < tier1 < tier2 < tier3`.
- `setConsumer` can only ever be called once, by the deployer
  (`wiringAccount`). Double-check the market address before calling —
  a wrong address bricks the adapter and it must be redeployed.

### 4e. Local testing alternative

For local tests only, `test/MockJurorRandomness.sol` implements the
same interface (deploy it, pass its address to `CawMarket`, call
`setConsumer`). **Never deploy the mock on a live network and never
point a production market at it** — its "random" words are supplied by
the caller (restricted to the mock's deployer after the production
review, but still fully predictable to them).

### 4f. Production caveat — read before any real deployment

The adapter speaks to the coordinator through a minimal local
interface whose ABI matches VRF v2.5; it does **not** inherit
Chainlink's official `VRFConsumerBaseV2Plus`. Before production use:

1. Re-implement the consumer side on `VRFConsumerBaseV2Plus`.
2. Re-verify the `RandomWordsRequest` struct and the `extraArgs`
   (ExtraArgsV1, native-payment flag) encoding against the target
   network's coordinator.
3. Measure `fulfillJurors` gas against a large staker registry (the
   draw is probe-capped at `MAX_DRAW_PROBES = 200`) and set
   `CALLBACK_GAS_LIMIT` accordingly.
4. Set `MIN_JUROR_STAKE` (currently 1,000 CAW base units in code) to a
   value that is meaningful against the escrow sizes the market will
   actually hold — this is a governance decision, not a code constant
   to copy blindly.

## 5. dApp

The dApp is a single self-contained HTML file (`dapp/index.html` in
the published repo). It is an **in-browser simulation/demo** — it does
not call these contracts. After a testnet deployment, record the
deployed addresses in this file's deployment notes (do not edit the
demo to imply connections that do not exist).

## 6. Post-deployment checklist

- [ ] `forge test` green on the exact commit being deployed
- [ ] Adapter registered as VRF consumer; subscription funded
- [ ] `setConsumer` called once, with the correct market address
- [ ] A test dispute completes end-to-end (request → fulfilment → vote → resolution)
- [ ] Deployer keys renounced/abandoned per the manifesto, after community review
- [ ] Deployment addresses published in the repo
