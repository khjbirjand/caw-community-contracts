// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IJurorRandomness, IJurorRandomnessConsumer} from "./IJurorRandomness.sol";

// Chainlink VRF v2.5 adapter for CawMarket juror draws - NOT deployed.
// Prototype, NOT audited, do NOT deploy to mainnet as-is.
//
// This adapter is deliberately self-contained: it speaks to the VRF
// coordinator through a minimal local interface whose ABI matches
// Chainlink VRF v2.5 (requestRandomWords / fulfillRandomWords), so this
// repo compiles without external dependencies. Before any production
// deployment, re-implement the consumer side on top of Chainlink's
// official VRFConsumerBaseV2Plus and re-verify the request struct and
// extraArgs encoding against the coordinator of the target network.
//
// What a real deployment still needs (none of this exists yet):
//   - a Chainlink VRF v2.5 subscription on the target network, funded
//     with LINK (or native gas token if native payment is enabled),
//   - this adapter registered as a consumer of that subscription,
//   - the network's coordinator address and gas lane (keyHash),
//   - the subscription id, passed to the constructor below.
//
// Wiring: the adapter's consumer (CawMarket) is set exactly once after
// deployment via setConsumer(), because CawMarket needs the provider
// address at construction time and the adapter needs the market address
// for callbacks - neither can name the other in its constructor.
// Whoever deploys should call setConsumer() once and then renounce /
// abandon the deployer key; the setter cannot be used again.

/// Minimal ABI-compatible view of the Chainlink VRF v2.5 coordinator.
interface IVRFCoordinatorV2Plus {
    struct RandomWordsRequest {
        bytes32 keyHash;
        uint256 subId;
        uint16 requestConfirmations;
        uint32 callbackGasLimit;
        uint32 numWords;
        bytes extraArgs;
    }

    function requestRandomWords(RandomWordsRequest calldata req) external returns (uint256 requestId);
}

contract ChainlinkVRFJurorRandomness is IJurorRandomness {
    IVRFCoordinatorV2Plus public immutable coordinator;
    uint256 public immutable subscriptionId;
    bytes32 public immutable keyHash;
    uint32 public constant CALLBACK_GAS_LIMIT = 500_000;
    uint16 public constant REQUEST_CONFIRMATIONS = 3;
    // VRF ExtraArgsV1 tag: bytes4(keccak256("VRF ExtraArgsV1")).
    bytes4 internal constant EXTRA_ARGS_V1_TAG = 0x92fd1338;

    address public consumer; // CawMarket; set once, then locked forever
    address public immutable wiringAccount; // deployer, only for setConsumer

    mapping(uint256 => uint256) public listingOfRequest; // requestId => listingId
    mapping(uint256 => bool) public requestOpen;

    event RandomnessRequested(uint256 indexed listingId, uint256 indexed requestId);
    event RandomnessFulfilled(uint256 indexed listingId, uint256 indexed requestId);
    event ConsumerSet(address indexed consumer);

    constructor(address _coordinator, uint256 _subscriptionId, bytes32 _keyHash) {
        require(_coordinator != address(0), "no coordinator");
        coordinator = IVRFCoordinatorV2Plus(_coordinator);
        subscriptionId = _subscriptionId;
        keyHash = _keyHash;
        wiringAccount = msg.sender;
    }

    /// One-time wiring. After this call the consumer can never change.
    function setConsumer(address _consumer) external {
        require(msg.sender == wiringAccount, "not wiring account");
        require(consumer == address(0), "consumer already set");
        require(_consumer != address(0), "zero consumer");
        consumer = _consumer;
        emit ConsumerSet(_consumer);
    }

    function requestRandomness(uint256 listingId) external returns (uint256 requestId) {
        require(msg.sender == consumer, "only consumer");
        // Pay with LINK from the subscription (nativePayment = false).
        bytes memory extraArgs = abi.encodePacked(EXTRA_ARGS_V1_TAG, abi.encode(false));
        requestId = coordinator.requestRandomWords(
            IVRFCoordinatorV2Plus.RandomWordsRequest({
                keyHash: keyHash,
                subId: subscriptionId,
                requestConfirmations: REQUEST_CONFIRMATIONS,
                callbackGasLimit: CALLBACK_GAS_LIMIT,
                numWords: 1,
                extraArgs: extraArgs
            })
        );
        listingOfRequest[requestId] = listingId;
        requestOpen[requestId] = true;
        emit RandomnessRequested(listingId, requestId);
    }

    /// Chainlink coordinator callback. Only the coordinator may call this,
    /// and each request can be fulfilled exactly once.
    function fulfillRandomWords(uint256 requestId, uint256[] calldata randomWords) external {
        require(msg.sender == address(coordinator), "only coordinator");
        require(requestOpen[requestId], "unknown/closed request");
        require(randomWords.length > 0, "no words");
        uint256 listingId = listingOfRequest[requestId];
        // Fix M-5: deliver FIRST and close the request only after the
        // consumer accepted the word. If the consumer call reverts, this
        // whole callback reverts and the request stays open in our books
        // instead of the randomness being silently consumed.
        IJurorRandomnessConsumer(consumer).fulfillJurors(listingId, randomWords[0]);
        requestOpen[requestId] = false;
        emit RandomnessFulfilled(listingId, requestId);
    }
}
