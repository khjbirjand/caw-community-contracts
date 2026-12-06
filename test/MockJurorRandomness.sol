// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IJurorRandomness, IJurorRandomnessConsumer} from "../contracts/IJurorRandomness.sol";

// TEST ONLY mock randomness provider for local testing of CawMarket.
// This file lives in test/ on purpose: it must never ship with the
// production contracts or appear in a deployment script.
//
// The "random" word is supplied by whoever calls fulfill(), so this
// contract provides NO unpredictability and NO verifiability. It exists
// only to exercise the request -> fulfill wiring of the jury draw on a
// local chain / in unit tests. NEVER deploy it on a live network and
// never point a production CawMarket at it - use
// ChainlinkVRFJurorRandomness there instead.

contract MockJurorRandomness is IJurorRandomness {
    address public consumer; // CawMarket; set once, then locked forever
    address public immutable wiringAccount; // deployer, only for setConsumer

    uint256 public nextRequestId = 1;
    mapping(uint256 => uint256) public listingOfRequest; // requestId => listingId
    mapping(uint256 => bool) public requestOpen;

    event RandomnessRequested(uint256 indexed listingId, uint256 indexed requestId);
    event RandomnessFulfilled(uint256 indexed listingId, uint256 indexed requestId, uint256 randomWord);
    event ConsumerSet(address indexed consumer);

    constructor() {
        wiringAccount = msg.sender;
    }

    /// One-time wiring, same pattern as the Chainlink adapter.
    function setConsumer(address _consumer) external {
        require(msg.sender == wiringAccount, "not wiring account");
        require(consumer == address(0), "consumer already set");
        require(_consumer != address(0), "zero consumer");
        consumer = _consumer;
        emit ConsumerSet(_consumer);
    }

    function requestRandomness(uint256 listingId) external returns (uint256 requestId) {
        require(msg.sender == consumer, "only consumer");
        requestId = nextRequestId++;
        listingOfRequest[requestId] = listingId;
        requestOpen[requestId] = true;
        emit RandomnessRequested(listingId, requestId);
    }

    /// Test helper: deliver `randomWord` for an open request, exactly as
    /// a real provider callback would.
    function fulfill(uint256 requestId, uint256 randomWord) external {
        // Production review fix H-8: only the deployer (wiring account)
        // may deliver words, so even a mistaken live deployment of this
        // mock is not open to arbitrary third parties.
        require(msg.sender == wiringAccount, "test deployer only");
        require(requestOpen[requestId], "unknown/closed request");
        requestOpen[requestId] = false;
        uint256 listingId = listingOfRequest[requestId];
        emit RandomnessFulfilled(listingId, requestId, randomWord);
        IJurorRandomnessConsumer(consumer).fulfillJurors(listingId, randomWord);
    }
}
