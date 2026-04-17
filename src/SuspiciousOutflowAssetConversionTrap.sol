// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {ITrap} from "./ITrap.sol";

interface ISuspiciousOutflowMetricsTarget {
    function getCustodyMetrics()
        external
        view
        returns (
            uint256 ethBalance,
            uint256 trxBridgeOut,
            uint256 stablecoinBalance,
            uint256 recentOutflow,
            uint256 wethRouteVolume,
            uint256 dexRouterTouches,
            uint256 bridgeRouterTouches,
            uint256 blockNumber,
            bool withdrawalsPaused
        );
}

contract SuspiciousOutflowAssetConversionTrap is ITrap {
    address public constant TARGET = address(0x0000000000000000000000000000000000001001);

    uint256 public constant REQUIRED_SAMPLES = 4;
    uint256 public constant BPS_DENOMINATOR = 10_000;
    uint256 public constant MIN_OUTFLOW_VALUE = 50_000 ether;
    uint256 public constant OUTFLOW_SPIKE_BPS = 1_500;
    uint256 public constant BALANCE_DROP_BPS = 1_000;
    uint256 public constant SUDDENNESS_MULTIPLIER = 3;

    struct CollectOutput {
        uint256 ethBalance;
        uint256 trxBridgeOut;
        uint256 stablecoinBalance;
        uint256 recentOutflow;
        uint256 wethRouteVolume;
        uint256 dexRouterTouches;
        uint256 bridgeRouterTouches;
        uint256 blockNumber;
        bool withdrawalsPaused;
        bool sampleValid;
    }

    function collect() external view returns (bytes memory) {
        if (TARGET.code.length == 0) {
            return abi.encode(
                CollectOutput({
                    ethBalance: 0,
                    trxBridgeOut: 0,
                    stablecoinBalance: 0,
                    recentOutflow: 0,
                    wethRouteVolume: 0,
                    dexRouterTouches: 0,
                    bridgeRouterTouches: 0,
                    blockNumber: block.number,
                    withdrawalsPaused: false,
                    sampleValid: false
                })
            );
        }

        try ISuspiciousOutflowMetricsTarget(TARGET).getCustodyMetrics() returns (
            uint256 ethBalance,
            uint256 trxBridgeOut,
            uint256 stablecoinBalance,
            uint256 recentOutflow,
            uint256 wethRouteVolume,
            uint256 dexRouterTouches,
            uint256 bridgeRouterTouches,
            uint256 blockNumber,
            bool withdrawalsPaused
        ) {
            return abi.encode(
                CollectOutput({
                    ethBalance: ethBalance,
                    trxBridgeOut: trxBridgeOut,
                    stablecoinBalance: stablecoinBalance,
                    recentOutflow: recentOutflow,
                    wethRouteVolume: wethRouteVolume,
                    dexRouterTouches: dexRouterTouches,
                    bridgeRouterTouches: bridgeRouterTouches,
                    blockNumber: blockNumber,
                    withdrawalsPaused: withdrawalsPaused,
                    sampleValid: true
                })
            );
        } catch {
            return abi.encode(
                CollectOutput({
                    ethBalance: 0,
                    trxBridgeOut: 0,
                    stablecoinBalance: 0,
                    recentOutflow: 0,
                    wethRouteVolume: 0,
                    dexRouterTouches: 0,
                    bridgeRouterTouches: 0,
                    blockNumber: block.number,
                    withdrawalsPaused: false,
                    sampleValid: false
                })
            );
        }
    }

    function shouldRespond(bytes[] calldata data) external pure returns (bool, bytes memory) {
        if (data.length < REQUIRED_SAMPLES) return (false, bytes(""));
        if (!_validWindow(data)) return (false, bytes(""));

        CollectOutput memory latest = abi.decode(data[0], (CollectOutput));
        if (latest.withdrawalsPaused) return (false, bytes(""));

        CollectOutput memory oldest = abi.decode(data[data.length - 1], (CollectOutput));
        uint256 oldestHoldings = _holdings(oldest);
        uint256 latestHoldings = _holdings(latest);
        if (oldestHoldings == 0 || oldestHoldings <= latestHoldings) return (false, bytes(""));

        bool largeOutflow = latest.recentOutflow >= MIN_OUTFLOW_VALUE
            && latest.recentOutflow * BPS_DENOMINATOR >= oldestHoldings * OUTFLOW_SPIKE_BPS;
        bool balanceDrop = (oldestHoldings - latestHoldings) * BPS_DENOMINATOR >= oldestHoldings * BALANCE_DROP_BPS;
        bool conversionRoute = latest.wethRouteVolume > oldest.wethRouteVolume
            || latest.trxBridgeOut > oldest.trxBridgeOut || latest.dexRouterTouches > oldest.dexRouterTouches
            || latest.bridgeRouterTouches > oldest.bridgeRouterTouches;
        bool sudden = _isSudden(data, latest.recentOutflow);

        if (largeOutflow && balanceDrop && conversionRoute && sudden) {
            return (true, abi.encodeWithSignature("pauseWithdrawals()"));
        }

        return (false, bytes(""));
    }

    function _holdings(CollectOutput memory item) internal pure returns (uint256) {
        return item.ethBalance + item.stablecoinBalance;
    }

    function _validWindow(bytes[] calldata data) internal pure returns (bool) {
        CollectOutput memory previous = abi.decode(data[0], (CollectOutput));
        if (!previous.sampleValid) return false;

        for (uint256 i = 1; i < data.length; i++) {
            CollectOutput memory current = abi.decode(data[i], (CollectOutput));
            if (!current.sampleValid) return false;
            if (previous.blockNumber != current.blockNumber + 1) return false;
            previous = current;
        }

        return true;
    }

    function _isSudden(bytes[] calldata data, uint256 latestOutflow) internal pure returns (bool) {
        uint256 historicalTotal;
        for (uint256 i = 1; i < data.length; i++) {
            CollectOutput memory previous = abi.decode(data[i], (CollectOutput));
            historicalTotal += previous.recentOutflow;
        }

        uint256 historicalAverage = historicalTotal / (data.length - 1);
        if (historicalAverage == 0) return latestOutflow >= MIN_OUTFLOW_VALUE;
        return latestOutflow >= historicalAverage * SUDDENNESS_MULTIPLIER;
    }
}
