// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IGovernance {
    enum ProposalType {
        HighConviction,
        Experimental,
        Operational
    }

    enum ProposalState {
        Pending,
        Active,
        Defeated,
        Succeeded,
        Queued,
        Executed,
        Canceled,
        Expired
    }

    enum VoteType {
        Against,
        For,
        Abstain
    }

    struct ProposalView {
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
        bool executed;
        bool canceled;
    }

    struct Receipt {
        bool hasVoted;
        VoteType support;
        uint256 votes;
    }

    /// @notice Deposit ETH into treasury and receive weighted voting power.
    function deposit() external payable;

    /// @notice Create a proposal for a treasury transfer.
    function propose(ProposalType pType, address recipient, uint256 amount, string calldata description)
        external
        returns (uint256 proposalId);

    /// @notice Cast a vote on an active proposal.
    function castVote(uint256 proposalId, VoteType support) external;

    /// @notice Delegate voting power to another member.
    function delegate(address delegatee) external;

    /// @notice Revoke delegation and restore direct voting.
    function undelegate() external;

    /// @notice Queue a succeeded proposal into timelock.
    function queue(uint256 proposalId) external;

    /// @notice Execute a queued proposal after timelock.
    function execute(uint256 proposalId) external;

    /// @notice Cancel a queued proposal during timelock.
    function cancel(uint256 proposalId) external;

    /// @notice Release reserved funds for an expired proposal.
    function releaseExpired(uint256 proposalId) external;

    /// @notice Get current weighted voting power for a member.
    function getVotingPower(address member) external view returns (uint256);

    /// @notice Get the current lifecycle state for a proposal.
    function getProposalState(uint256 proposalId) external view returns (ProposalState);

    /// @notice Get proposal details for on-chain querying.
    function getProposal(uint256 proposalId) external view returns (ProposalView memory);

    /// @notice Get an individual vote receipt for a proposal.
    function getReceipt(uint256 proposalId, address voter) external view returns (Receipt memory);
}