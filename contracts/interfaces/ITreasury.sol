// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IGovernance} from "./IGovernance.sol";

interface ITreasury {
    struct AllocationConfig {
        uint16 approvalBps;
        uint16 quorumBps;
        uint32 timelockSeconds;
        uint16 allocationBps;
    }

    /// @notice Get available funds in a proposal bucket.
    function getAvailableInBucket(IGovernance.ProposalType proposalType) external view returns (uint256);

    /// @notice Get approval, quorum, and timelock configuration for a bucket.
    function getConfig(IGovernance.ProposalType proposalType) external view returns (AllocationConfig memory);
}