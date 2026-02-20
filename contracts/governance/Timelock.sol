// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

abstract contract Timelock {
    uint256 public immutable GRACE_PERIOD;

    constructor(uint256 gracePeriodSeconds) {
        GRACE_PERIOD = gracePeriodSeconds;
    }

    function _canExecute(uint256 eta) internal view returns (bool) {
        return block.timestamp >= eta && block.timestamp <= eta + GRACE_PERIOD;
    }

    function _isExpired(uint256 eta) internal view returns (bool) {
        return block.timestamp > eta + GRACE_PERIOD;
    }
}