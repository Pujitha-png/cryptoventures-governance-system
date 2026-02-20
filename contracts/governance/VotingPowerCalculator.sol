// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

contract VotingPowerCalculator {
    uint256 internal constant POWER_SCALE = 1e9;

    /// @notice Calculates weighted voting power from raw stake using square-root weighting.
    /// @dev votingPower = sqrt(stakeWei). This reduces whale dominance compared to linear voting.
    function _weightedPower(uint256 stakeWei) internal pure returns (uint256) {
        if (stakeWei == 0) return 0;
        return Math.sqrt(stakeWei);
    }

    /// @notice Converts weighted power into approximate ETH units for UI readability.
    function _humanReadablePower(uint256 weightedPower) internal pure returns (uint256) {
        return weightedPower / POWER_SCALE;
    }
}