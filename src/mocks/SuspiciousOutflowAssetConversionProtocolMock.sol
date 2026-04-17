// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract SuspiciousOutflowAssetConversionProtocolMock {
    uint256 public ethBalance;
    uint256 public trxBridgeOut;
    uint256 public stablecoinBalance;
    uint256 public recentOutflow;
    uint256 public wethRouteVolume;
    uint256 public dexRouterTouches;
    uint256 public bridgeRouterTouches;
    bool public withdrawalsPaused;

    error WithdrawalsPaused();

    function seedHealthy() external {
        ethBalance = 25_000 ether;
        trxBridgeOut = 0;
        stablecoinBalance = 975_000 ether;
        recentOutflow = 5_000 ether;
        wethRouteVolume = 0;
        dexRouterTouches = 0;
        bridgeRouterTouches = 0;
        withdrawalsPaused = false;
    }

    function stageSuspiciousOutflow() external {
        stablecoinBalance = 760_000 ether;
        ethBalance = 42_000 ether;
        recentOutflow = 180_000 ether;
        wethRouteVolume = 75_000 ether;
        trxBridgeOut = 45_000 ether;
        dexRouterTouches = 3;
        bridgeRouterTouches = 2;
    }

    function stageGradualWithdrawal() external {
        stablecoinBalance = 940_000 ether;
        ethBalance = 25_000 ether;
        recentOutflow = 18_000 ether;
        wethRouteVolume = 0;
        trxBridgeOut = 0;
        dexRouterTouches = 0;
        bridgeRouterTouches = 0;
    }

    function completeEmergencyDrain() external {
        if (withdrawalsPaused) revert WithdrawalsPaused();
        stablecoinBalance = 100_000 ether;
        ethBalance = 5_000 ether;
        recentOutflow = 650_000 ether;
    }

    function pauseWithdrawals() external {
        withdrawalsPaused = true;
    }

    function getCustodyMetrics()
        external
        view
        returns (uint256, uint256, uint256, uint256, uint256, uint256, uint256, uint256, bool)
    {
        return (
            ethBalance,
            trxBridgeOut,
            stablecoinBalance,
            recentOutflow,
            wethRouteVolume,
            dexRouterTouches,
            bridgeRouterTouches,
            block.number,
            withdrawalsPaused
        );
    }
}
