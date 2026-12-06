// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// Juror randomness abstraction for CawMarket dispute juries.
//
// Jurors must NEVER be derived from blockhash, block.prevrandao or
// block.timestamp: all three are visible to / influenceable by block
// producers and other callers, so a dispute outcome could be gamed by
// choosing when to open a dispute. Randomness for a jury draw must come
// from a verifiable source (Chainlink VRF in production) that is unknown
// at dispute-open time and delivered asynchronously.
//
// Flow:
//   1. CawMarket.openDispute() calls requestRandomness(listingId).
//   2. The provider later calls back CawMarket.fulfillJurors(listingId,
//      randomWord) exactly once for that dispute.
//   3. CawMarket expands the single random word locally (keccak256 of
//      word + counter) to walk the staker registry. The expansion is
//      deterministic, but the word itself is the verifiable secret.
//
// Implementations in this repo:
//   - ChainlinkVRFJurorRandomness.sol - production adapter (Chainlink
//     VRF v2.5, subscription-funded). NOT deployed anywhere yet.
//   - test/MockJurorRandomness.sol - TEST ONLY local provider (kept in
//     test/ on purpose); its "random"
//     words are supplied by the caller, so it proves the wiring, not
//     the randomness. Never use it on a live network.

interface IJurorRandomness {
    /// Ask for one random word for the jury draw of `listingId`.
    /// Called by the consumer (CawMarket) when a dispute opens.
    /// Returns a provider-specific request id.
    function requestRandomness(uint256 listingId) external returns (uint256 requestId);
}

interface IJurorRandomnessConsumer {
    /// Deliver the random word for a previously requested draw.
    /// Must only be callable by the consumer's randomness provider.
    function fulfillJurors(uint256 listingId, uint256 randomWord) external;
}
