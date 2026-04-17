// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IWithdrawalCircuitBreaker {
    function pauseWithdrawals() external;
}

contract SuspiciousOutflowAssetConversionResponse {
    address public constant DROSERA_PROTOCOL = address(0x000000000000000000000000000000000000d0A0);
    address public constant TARGET = address(0x0000000000000000000000000000000000001001);

    bool public incidentHandled;

    event WithdrawalsPaused(address indexed target);

    error NotDrosera();

    function pauseWithdrawals() external {
        if (msg.sender != DROSERA_PROTOCOL) revert NotDrosera();
        incidentHandled = true;
        if (TARGET.code.length > 0) {
            IWithdrawalCircuitBreaker(TARGET).pauseWithdrawals();
        }
        emit WithdrawalsPaused(TARGET);
    }
}
