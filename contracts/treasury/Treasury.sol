// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ITreasury} from "../interfaces/ITreasury.sol";
import {IGovernance} from "../interfaces/IGovernance.sol";

abstract contract Treasury is ITreasury {
    struct TreasuryBucket {
        uint256 spent;
        uint256 reserved;
        AllocationConfig config;
    }

    uint256 internal _totalDeposits;
    mapping(IGovernance.ProposalType => TreasuryBucket) internal _buckets;

    event TreasuryDeposited(address indexed member, uint256 amount, uint256 newTotalDeposits);
    event BucketSpent(IGovernance.ProposalType indexed proposalType, uint256 amount, uint256 totalSpent);
    event BucketReserved(IGovernance.ProposalType indexed proposalType, uint256 amount, uint256 totalReserved);
    event BucketReservationReleased(IGovernance.ProposalType indexed proposalType, uint256 amount, uint256 totalReserved);

    function _initTreasuryConfig() internal {
        _buckets[IGovernance.ProposalType.HighConviction].config = AllocationConfig({
            approvalBps: 6000,
            quorumBps: 4000,
            timelockSeconds: uint32(7 days),
            allocationBps: 6000
        });

        _buckets[IGovernance.ProposalType.Experimental].config = AllocationConfig({
            approvalBps: 5000,
            quorumBps: 2500,
            timelockSeconds: uint32(3 days),
            allocationBps: 3000
        });

        _buckets[IGovernance.ProposalType.Operational].config = AllocationConfig({
            approvalBps: 5000,
            quorumBps: 1500,
            timelockSeconds: uint32(1 days),
            allocationBps: 1000
        });
    }

    function getAvailableInBucket(IGovernance.ProposalType proposalType) public view returns (uint256) {
        TreasuryBucket storage bucket = _buckets[proposalType];
        uint256 bucketCapacity = (_totalDeposits * bucket.config.allocationBps) / 10000;
        uint256 committed = bucket.spent + bucket.reserved;
        if (committed >= bucketCapacity) {
            return 0;
        }
        return bucketCapacity - committed;
    }

    function getConfig(IGovernance.ProposalType proposalType) public view returns (AllocationConfig memory) {
        return _buckets[proposalType].config;
    }

    function _recordDeposit(address member, uint256 amount) internal {
        _totalDeposits += amount;
        emit TreasuryDeposited(member, amount, _totalDeposits);
    }

    function _recordSpend(IGovernance.ProposalType proposalType, uint256 amount) internal {
        _buckets[proposalType].spent += amount;
        emit BucketSpent(proposalType, amount, _buckets[proposalType].spent);
    }

    function _reserveBucket(IGovernance.ProposalType proposalType, uint256 amount) internal {
        _buckets[proposalType].reserved += amount;
        emit BucketReserved(proposalType, amount, _buckets[proposalType].reserved);
    }

    function _releaseReservation(IGovernance.ProposalType proposalType, uint256 amount) internal {
        _buckets[proposalType].reserved -= amount;
        emit BucketReservationReleased(proposalType, amount, _buckets[proposalType].reserved);
    }
}