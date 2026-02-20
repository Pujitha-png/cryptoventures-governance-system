// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Pausable} from "@openzeppelin/contracts/utils/Pausable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {DAOAccessControl} from "../access/AccessControl.sol";
import {IGovernance} from "../interfaces/IGovernance.sol";
import {Treasury} from "../treasury/Treasury.sol";
import {Timelock} from "./Timelock.sol";
import {VotingPowerCalculator} from "./VotingPowerCalculator.sol";

contract DAOGovernance is
    IGovernance,
    DAOAccessControl,
    Treasury,
    Timelock,
    VotingPowerCalculator,
    Pausable,
    ReentrancyGuard
{
    struct ProposalCore {
        uint256 id;
        address proposer;
        ProposalType proposalType;
        address recipient;
        uint256 amount;
        string description;
        uint64 startTime;
        uint64 endTime;
        uint128 forVotes;
        uint128 againstVotes;
        uint128 abstainVotes;
        uint64 eta;
        uint128 totalPowerSnapshot;
        bool executed;
        bool canceled;
        bool reserved;
    }

    struct MemberStake {
        uint256 stakeWei;
        uint128 weightedPower;
    }

    uint8 public constant MAX_ACTIVE_PROPOSALS_PER_MEMBER = 3;
    uint256 public immutable VOTING_DELAY;
    uint256 public immutable VOTING_PERIOD;
    uint256 public immutable MIN_PROPOSAL_POWER;
    uint256 public immutable OPERATIONAL_FAST_TRACK_LIMIT;

    uint256 public proposalCount;
    uint128 private _totalWeightedPower;

    mapping(address => MemberStake) public members;
    mapping(address => address) public delegates;
    mapping(address => address[]) private _delegatorsOf;
    mapping(address => mapping(address => uint256)) private _delegatorIndex;

    mapping(uint256 => ProposalCore) private _proposals;
    mapping(uint256 => mapping(address => Receipt)) private _receipts;
    mapping(address => uint256) public activeProposalsByMember;

    event ProposalCreated(
        uint256 indexed proposalId,
        address indexed proposer,
        ProposalType indexed proposalType,
        uint256 amount,
        address recipient,
        string description,
        uint256 startTime,
        uint256 endTime
    );
    event VoteCast(uint256 indexed proposalId, address indexed voter, uint8 support, uint256 weight);
    event DelegationChanged(address indexed delegator, address indexed fromDelegate, address indexed toDelegate);
    event ProposalQueued(uint256 indexed proposalId, uint256 eta);
    event ProposalExecuted(uint256 indexed proposalId, address indexed recipient, uint256 amount);
    event ProposalCanceled(uint256 indexed proposalId, address indexed guardian);
    event ProposalExpired(uint256 indexed proposalId);
    event FundsTransferred(uint256 indexed proposalId, address indexed recipient, uint256 amount);
    event EmergencyPause(address indexed guardian);
    event EmergencyUnpause(address indexed guardian);

    error NotMember();
    error InvalidProposal();
    error InvalidVote();
    error AlreadyVoted();
    error DelegatedCannotVote();
    error ThresholdNotMet();
    error QuorumNotMet();
    error InsufficientBucketFunds();
    error NotExecutableYet();
    error ExecutionWindowExpired();
    error TransferFailed();

    /// @notice Creates the DAO governance system with configurable voting timings and stake thresholds.
    /// @param votingDelaySeconds Delay from proposal creation to voting start.
    /// @param votingPeriodSeconds Active voting window duration.
    /// @param minProposalPower Minimum weighted voting power required to create proposals.
    /// @param gracePeriodSeconds Timelock grace period after ETA for execution.
    /// @param operationalFastTrackLimit ETH amount limit for lower operational thresholds.
    constructor(
        uint256 votingDelaySeconds,
        uint256 votingPeriodSeconds,
        uint256 minProposalPower,
        uint256 gracePeriodSeconds,
        uint256 operationalFastTrackLimit
    ) Timelock(gracePeriodSeconds) {
        VOTING_DELAY = votingDelaySeconds;
        VOTING_PERIOD = votingPeriodSeconds;
        MIN_PROPOSAL_POWER = minProposalPower;
        OPERATIONAL_FAST_TRACK_LIMIT = operationalFastTrackLimit;

        _grantRole(DEFAULT_ADMIN_ROLE, msg.sender);
        _grantRole(EXECUTOR_ROLE, msg.sender);
        _grantRole(GUARDIAN_ROLE, msg.sender);

        _initTreasuryConfig();
    }

    receive() external payable {
        deposit();
    }

    /// @notice Deposits ETH into treasury and updates governance power for the sender.
    function deposit() public payable whenNotPaused {
        if (msg.value == 0) revert NotMember();

        MemberStake storage member = members[msg.sender];
        uint128 previousPower = member.weightedPower;

        member.stakeWei += msg.value;
        uint128 newPower = uint128(_weightedPower(member.stakeWei));
        member.weightedPower = newPower;

        _totalWeightedPower = _totalWeightedPower + newPower - previousPower;
        _recordDeposit(msg.sender, msg.value);

        _grantRole(VOTER_ROLE, msg.sender);
        if (newPower >= MIN_PROPOSAL_POWER) {
            _grantRole(PROPOSER_ROLE, msg.sender);
        }
    }

    /// @notice Returns weighted voting power for an address including delegated voting power.
    function getVotingPower(address member) public view returns (uint256) {
        uint256 ownPower = members[member].weightedPower;
        return ownPower + _activeDelegatedPower(member, 0);
    }

    /// @notice Creates a proposal for treasury transfer under one proposal type.
    function propose(ProposalType pType, address recipient, uint256 amount, string calldata description)
        external
        whenNotPaused
        returns (uint256 proposalId)
    {
        if (!hasRole(PROPOSER_ROLE, msg.sender)) revert ThresholdNotMet();
        if (members[msg.sender].weightedPower < MIN_PROPOSAL_POWER) revert ThresholdNotMet();
        if (recipient == address(0) || amount == 0) revert InvalidProposal();
        if (activeProposalsByMember[msg.sender] >= MAX_ACTIVE_PROPOSALS_PER_MEMBER) revert InvalidProposal();
        if (amount > getAvailableInBucket(pType)) revert InsufficientBucketFunds();

        proposalId = ++proposalCount;
        ProposalCore storage p = _proposals[proposalId];
        p.id = proposalId;
        p.proposer = msg.sender;
        p.proposalType = pType;
        p.recipient = recipient;
        p.amount = amount;
        p.description = description;
        p.startTime = uint64(block.timestamp + VOTING_DELAY);
        p.endTime = uint64(uint256(p.startTime) + VOTING_PERIOD);
        p.totalPowerSnapshot = _totalWeightedPower;

        activeProposalsByMember[msg.sender] += 1;

        emit ProposalCreated(proposalId, msg.sender, pType, amount, recipient, description, p.startTime, p.endTime);
    }

    /// @notice Returns the current proposal state derived from lifecycle and timestamps.
    function getProposalState(uint256 proposalId) public view returns (ProposalState) {
        ProposalCore storage p = _proposals[proposalId];
        if (p.id == 0) revert InvalidProposal();

        if (p.canceled) return ProposalState.Canceled;
        if (p.executed) return ProposalState.Executed;
        if (block.timestamp < p.startTime) return ProposalState.Pending;
        if (block.timestamp <= p.endTime) return ProposalState.Active;

        if (!_isSucceeded(p)) {
            return ProposalState.Defeated;
        }

        if (p.eta == 0) return ProposalState.Succeeded;
        if (_isExpired(p.eta)) return ProposalState.Expired;
        return ProposalState.Queued;
    }

    /// @notice Casts a vote on an active proposal. One vote per address per proposal.
    function castVote(uint256 proposalId, VoteType support) external whenNotPaused {
        if (!hasRole(VOTER_ROLE, msg.sender)) revert NotMember();
        if (uint8(support) > 2) revert InvalidVote();

        ProposalCore storage p = _proposals[proposalId];
        if (p.id == 0) revert InvalidProposal();
        if (getProposalState(proposalId) != ProposalState.Active) revert InvalidProposal();

        Receipt storage receipt = _receipts[proposalId][msg.sender];
        if (receipt.hasVoted) revert AlreadyVoted();
        if (delegates[msg.sender] != address(0)) revert DelegatedCannotVote();

        uint256 weight = _votingPowerForProposal(msg.sender, proposalId);
        if (weight == 0) revert NotMember();

        receipt.hasVoted = true;
        receipt.support = support;
        receipt.votes = weight;

        if (support == VoteType.For) {
            p.forVotes += uint128(weight);
        } else if (support == VoteType.Against) {
            p.againstVotes += uint128(weight);
        } else {
            p.abstainVotes += uint128(weight);
        }

        emit VoteCast(proposalId, msg.sender, uint8(support), weight);
    }

    /// @notice Delegates sender voting power to another member. Revocable via undelegate.
    function delegate(address delegatee) external whenNotPaused {
        if (delegatee == address(0) || delegatee == msg.sender) revert InvalidProposal();
        if (members[msg.sender].weightedPower == 0 || members[delegatee].weightedPower == 0) revert NotMember();
        if (_createsDelegationLoop(msg.sender, delegatee)) revert InvalidProposal();

        address previous = delegates[msg.sender];
        if (previous == delegatee) return;

        _setDelegate(msg.sender, previous, delegatee);
        emit DelegationChanged(msg.sender, previous, delegatee);
    }

    /// @notice Removes delegation and restores direct voting for the sender.
    function undelegate() external whenNotPaused {
        address previous = delegates[msg.sender];
        if (previous == address(0)) return;
        _setDelegate(msg.sender, previous, address(0));
        emit DelegationChanged(msg.sender, previous, address(0));
    }

    /// @notice Queues a succeeded proposal into timelock with type-specific delay.
    function queue(uint256 proposalId) external whenNotPaused {
        ProposalCore storage p = _proposals[proposalId];
        if (p.id == 0) revert InvalidProposal();
        if (getProposalState(proposalId) != ProposalState.Succeeded) revert InvalidProposal();
        if (p.amount > getAvailableInBucket(p.proposalType)) revert InsufficientBucketFunds();

        uint256 delay = _effectiveTimelock(p.proposalType, p.amount);
        p.eta = uint64(block.timestamp + delay);
        p.reserved = true;
        _reserveBucket(p.proposalType, p.amount);

        if (activeProposalsByMember[p.proposer] > 0) {
            activeProposalsByMember[p.proposer] -= 1;
        }

        emit ProposalQueued(proposalId, p.eta);
    }

    /// @notice Executes a queued proposal after timelock, transferring ETH to recipient.
    function execute(uint256 proposalId) external nonReentrant whenNotPaused onlyRole(EXECUTOR_ROLE) {
        ProposalCore storage p = _proposals[proposalId];
        if (p.id == 0) revert InvalidProposal();
        ProposalState state = getProposalState(proposalId);
        if (state != ProposalState.Queued) {
            if (state == ProposalState.Expired) revert ExecutionWindowExpired();
            revert InvalidProposal();
        }

        if (!_canExecute(p.eta)) revert NotExecutableYet();
        if (!p.reserved && p.amount > getAvailableInBucket(p.proposalType)) revert InsufficientBucketFunds();
        if (address(this).balance < p.amount) revert InsufficientBucketFunds();

        p.executed = true;
        if (p.reserved) {
            p.reserved = false;
            _releaseReservation(p.proposalType, p.amount);
        }
        _recordSpend(p.proposalType, p.amount);

        (bool ok,) = p.recipient.call{value: p.amount}("");
        if (!ok) revert TransferFailed();

        emit ProposalExecuted(proposalId, p.recipient, p.amount);
        emit FundsTransferred(proposalId, p.recipient, p.amount);
    }

    /// @notice Cancels a queued proposal during timelock. Only guardian can call.
    function cancel(uint256 proposalId) external onlyRole(GUARDIAN_ROLE) {
        ProposalCore storage p = _proposals[proposalId];
        if (p.id == 0) revert InvalidProposal();
        if (getProposalState(proposalId) != ProposalState.Queued) revert InvalidProposal();

        p.canceled = true;
        if (p.reserved) {
            p.reserved = false;
            _releaseReservation(p.proposalType, p.amount);
        }
        emit ProposalCanceled(proposalId, msg.sender);
    }

    /// @notice Pauses governance operations in emergencies. Guardian-only.
    function pause() external onlyRole(GUARDIAN_ROLE) {
        _pause();
        emit EmergencyPause(msg.sender);
    }

    /// @notice Unpauses governance operations. Guardian-only.
    function unpause() external onlyRole(GUARDIAN_ROLE) {
        _unpause();
        emit EmergencyUnpause(msg.sender);
    }

    /// @notice Returns complete proposal details.
    function getProposal(uint256 proposalId) external view returns (ProposalView memory) {
        ProposalCore storage p = _proposals[proposalId];
        if (p.id == 0) revert InvalidProposal();
        return ProposalView({
            id: p.id,
            proposer: p.proposer,
            proposalType: p.proposalType,
            recipient: p.recipient,
            amount: p.amount,
            description: p.description,
            startTime: p.startTime,
            endTime: p.endTime,
            forVotes: p.forVotes,
            againstVotes: p.againstVotes,
            abstainVotes: p.abstainVotes,
            eta: p.eta,
            executed: p.executed,
            canceled: p.canceled
        });
    }

    /// @notice Returns a voter's receipt for a proposal.
    function getReceipt(uint256 proposalId, address voter) external view returns (Receipt memory) {
        return _receipts[proposalId][voter];
    }

    /// @notice Returns aggregate weighted power at latest state.
    function totalWeightedVotingPower() external view returns (uint256) {
        return _totalWeightedPower;
    }

    /// @notice Returns direct delegate address for a member.
    function getDelegate(address member) external view returns (address) {
        return delegates[member];
    }

    /// @notice Releases reserved funds for an expired proposal.
    function releaseExpired(uint256 proposalId) external {
        ProposalCore storage p = _proposals[proposalId];
        if (p.id == 0) revert InvalidProposal();
        if (getProposalState(proposalId) != ProposalState.Expired) revert InvalidProposal();
        if (p.reserved) {
            p.reserved = false;
            _releaseReservation(p.proposalType, p.amount);
        }
        emit ProposalExpired(proposalId);
    }

    function _isSucceeded(ProposalCore storage p) internal view returns (bool) {
        uint256 totalParticipating = uint256(p.forVotes) + uint256(p.againstVotes) + uint256(p.abstainVotes);
        if (totalParticipating == 0) {
            return false;
        }

        uint256 quorum = _quorumRequired(p);
        if (totalParticipating < quorum) {
            return false;
        }

        uint256 approval = _approvalRequired(p, totalParticipating);
        return uint256(p.forVotes) > uint256(p.againstVotes) && uint256(p.forVotes) >= approval;
    }

    function _quorumRequired(ProposalCore storage p) internal view returns (uint256) {
        uint256 quorumBps = _buckets[p.proposalType].config.quorumBps;
        if (p.proposalType == ProposalType.Operational && p.amount <= OPERATIONAL_FAST_TRACK_LIMIT) {
            quorumBps = 1000;
        }
        return (uint256(p.totalPowerSnapshot) * quorumBps) / 10000;
    }

    function _approvalRequired(ProposalCore storage p, uint256 totalParticipating) internal view returns (uint256) {
        uint256 approvalBps = _buckets[p.proposalType].config.approvalBps;
        if (p.proposalType == ProposalType.Operational && p.amount <= OPERATIONAL_FAST_TRACK_LIMIT) {
            approvalBps = 4000;
        }
        return (totalParticipating * approvalBps) / 10000;
    }

    function _effectiveTimelock(ProposalType proposalType, uint256 amount) internal view returns (uint256) {
        uint256 baseDelay = _buckets[proposalType].config.timelockSeconds;
        if (proposalType == ProposalType.Operational && amount <= OPERATIONAL_FAST_TRACK_LIMIT) {
            return 12 hours;
        }
        return baseDelay;
    }

    function _votingPowerForProposal(address voter, uint256 proposalId) internal view returns (uint256) {
        uint256 own = members[voter].weightedPower;
        uint256 delegated = _activeDelegatedPower(voter, proposalId);
        return own + delegated;
    }

    function _activeDelegatedPower(address delegatee, uint256 proposalId) internal view returns (uint256 delegatedPower) {
        address[] storage list = _delegatorsOf[delegatee];
        for (uint256 i = 0; i < list.length; i++) {
            address delegator = list[i];
            if (delegates[delegator] == delegatee && !_receipts[proposalId][delegator].hasVoted) {
                delegatedPower += members[delegator].weightedPower;
            }
        }
    }

    function _setDelegate(address delegator, address from, address to) internal {
        if (from != address(0)) {
            uint256 idxPlusOne = _delegatorIndex[from][delegator];
            if (idxPlusOne != 0) {
                uint256 idx = idxPlusOne - 1;
                uint256 lastIdx = _delegatorsOf[from].length - 1;
                if (idx != lastIdx) {
                    address swapped = _delegatorsOf[from][lastIdx];
                    _delegatorsOf[from][idx] = swapped;
                    _delegatorIndex[from][swapped] = idx + 1;
                }
                _delegatorsOf[from].pop();
                _delegatorIndex[from][delegator] = 0;
            }
        }

        delegates[delegator] = to;

        if (to != address(0) && _delegatorIndex[to][delegator] == 0) {
            _delegatorsOf[to].push(delegator);
            _delegatorIndex[to][delegator] = _delegatorsOf[to].length;
        }
    }

    function _createsDelegationLoop(address delegator, address delegatee) internal view returns (bool) {
        address current = delegatee;
        while (current != address(0)) {
            if (current == delegator) return true;
            current = delegates[current];
        }
        return false;
    }
}