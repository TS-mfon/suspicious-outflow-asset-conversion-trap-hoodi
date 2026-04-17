// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../src/SuspiciousOutflowAssetConversionTrap.sol";
import "../src/SuspiciousOutflowAssetConversionResponse.sol";
import "../src/mocks/SuspiciousOutflowAssetConversionProtocolMock.sol";

interface Vm {
    function etch(address target, bytes calldata newRuntimeBytecode) external;
    function prank(address sender) external;
    function roll(uint256 blockNumber) external;
}

contract TestBase {
    Vm internal constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    address internal constant TARGET = address(0x0000000000000000000000000000000000001001);
    address internal constant DROSERA = address(0x000000000000000000000000000000000000d0A0);

    function assertTrue(bool value, string memory reason) internal pure {
        require(value, reason);
    }

    function assertFalse(bool value, string memory reason) internal pure {
        require(!value, reason);
    }

    function assertEq(uint256 a, uint256 b, string memory reason) internal pure {
        require(a == b, reason);
    }

    function assertEq(bytes4 a, bytes4 b, string memory reason) internal pure {
        require(a == b, reason);
    }

    function _deploy()
        internal
        returns (
            SuspiciousOutflowAssetConversionTrap trap,
            SuspiciousOutflowAssetConversionResponse response,
            SuspiciousOutflowAssetConversionProtocolMock protocol
        )
    {
        SuspiciousOutflowAssetConversionProtocolMock protocolImpl = new SuspiciousOutflowAssetConversionProtocolMock();
        vm.etch(TARGET, address(protocolImpl).code);
        protocol = SuspiciousOutflowAssetConversionProtocolMock(TARGET);
        protocol.seedHealthy();
        trap = new SuspiciousOutflowAssetConversionTrap();
        response = new SuspiciousOutflowAssetConversionResponse();
    }

    function _samples(
        SuspiciousOutflowAssetConversionTrap trap,
        SuspiciousOutflowAssetConversionProtocolMock protocol,
        uint256 mode
    ) internal returns (bytes[] memory data) {
        data = new bytes[](4);
        data[data.length - 1] = trap.collect();
        vm.roll(block.number + 1);
        data[data.length - 2] = trap.collect();
        vm.roll(block.number + 1);
        data[data.length - 3] = trap.collect();
        vm.roll(block.number + 1);
        if (mode == 1) {
            protocol.stageSuspiciousOutflow();
        } else if (mode == 2) {
            protocol.stageGradualWithdrawal();
        }
        data[0] = trap.collect();
    }
}

contract TrapLifecycleTest is TestBase {
    function testCollectDecodesHealthyState() public {
        (SuspiciousOutflowAssetConversionTrap trap,,) = _deploy();
        SuspiciousOutflowAssetConversionTrap.CollectOutput memory out =
            abi.decode(trap.collect(), (SuspiciousOutflowAssetConversionTrap.CollectOutput));
        assertEq(out.stablecoinBalance, 975_000 ether, "stablecoin balance encoded");
        assertEq(out.blockNumber, block.number, "block number encoded");
        assertTrue(out.sampleValid, "healthy target sample is valid");
    }

    function testCollectMarksMissingTargetInvalid() public {
        SuspiciousOutflowAssetConversionTrap trap = new SuspiciousOutflowAssetConversionTrap();
        SuspiciousOutflowAssetConversionTrap.CollectOutput memory out =
            abi.decode(trap.collect(), (SuspiciousOutflowAssetConversionTrap.CollectOutput));
        assertFalse(out.sampleValid, "missing target sample is invalid");
        assertEq(out.stablecoinBalance, 0, "missing target must not fabricate holdings");
    }

    function testShouldRespondFalseOnHealthyWindow() public {
        (SuspiciousOutflowAssetConversionTrap trap,, SuspiciousOutflowAssetConversionProtocolMock protocol) = _deploy();
        (bool ok,) = trap.shouldRespond(_samples(trap, protocol, 0));
        assertFalse(ok, "healthy window must not trigger");
    }

    function testShouldRespondFalseOnGradualWithdrawal() public {
        (SuspiciousOutflowAssetConversionTrap trap,, SuspiciousOutflowAssetConversionProtocolMock protocol) = _deploy();
        (bool ok,) = trap.shouldRespond(_samples(trap, protocol, 2));
        assertFalse(ok, "gradual withdrawals without conversion route must not trigger");
    }

    function testShouldRespondTrueOnSuspiciousOutflowAndConversion() public {
        (SuspiciousOutflowAssetConversionTrap trap,, SuspiciousOutflowAssetConversionProtocolMock protocol) = _deploy();
        (bool ok, bytes memory payload) = trap.shouldRespond(_samples(trap, protocol, 1));
        assertTrue(ok, "multi-signal suspicious outflow must trigger");
        bytes4 selector;
        assembly {
            selector := mload(add(payload, 32))
        }
        assertEq(selector, SuspiciousOutflowAssetConversionResponse.pauseWithdrawals.selector, "response selector");
    }

    function testShouldRespondFalseOnReversedWindow() public {
        (SuspiciousOutflowAssetConversionTrap trap,, SuspiciousOutflowAssetConversionProtocolMock protocol) = _deploy();
        bytes[] memory contiguous = _samples(trap, protocol, 1);
        bytes[] memory reversed = new bytes[](4);
        for (uint256 i = 0; i < contiguous.length; i++) {
            reversed[i] = contiguous[contiguous.length - 1 - i];
        }

        (bool ok,) = trap.shouldRespond(reversed);
        assertFalse(ok, "oldest-first window must not trigger");
    }

    function testShouldRespondFalseOnGappedWindow() public {
        (SuspiciousOutflowAssetConversionTrap trap,, SuspiciousOutflowAssetConversionProtocolMock protocol) = _deploy();
        bytes[] memory data = new bytes[](4);

        data[3] = trap.collect();
        vm.roll(block.number + 1);
        data[2] = trap.collect();
        vm.roll(block.number + 2);
        data[1] = trap.collect();
        vm.roll(block.number + 1);
        protocol.stageSuspiciousOutflow();
        data[0] = trap.collect();

        (bool ok,) = trap.shouldRespond(data);
        assertFalse(ok, "non-contiguous window must not trigger");
    }

    function testShouldRespondFalseOnInvalidSample() public {
        (SuspiciousOutflowAssetConversionTrap trap,, SuspiciousOutflowAssetConversionProtocolMock protocol) = _deploy();
        bytes[] memory data = _samples(trap, protocol, 1);
        SuspiciousOutflowAssetConversionTrap.CollectOutput memory invalid =
            abi.decode(data[1], (SuspiciousOutflowAssetConversionTrap.CollectOutput));
        invalid.sampleValid = false;
        data[1] = abi.encode(invalid);

        (bool ok,) = trap.shouldRespond(data);
        assertFalse(ok, "invalid sample must not trigger");
    }
}

contract ContainmentTest is TestBase {
    function testEmergencyDrainContainedWithTrapResponse() public {
        (
            SuspiciousOutflowAssetConversionTrap trap,
            SuspiciousOutflowAssetConversionResponse response,
            SuspiciousOutflowAssetConversionProtocolMock protocol
        ) = _deploy();

        (bool ok, bytes memory payload) = trap.shouldRespond(_samples(trap, protocol, 1));
        assertTrue(ok, "trap must trigger before completion");

        vm.prank(DROSERA);
        (bool callOk,) = address(response).call(payload);
        assertTrue(callOk, "drosera response call must succeed");
        assertTrue(protocol.withdrawalsPaused(), "protocol withdrawals paused");

        bool reverted;
        try protocol.completeEmergencyDrain() {}
        catch {
            reverted = true;
        }
        assertTrue(reverted, "drain must revert after response");
    }
}

contract ResponseAuthorizationTest is TestBase {
    function testOnlyDroseraCanPauseWithdrawals() public {
        (, SuspiciousOutflowAssetConversionResponse response,) = _deploy();
        bool reverted;
        try response.pauseWithdrawals() {}
        catch {
            reverted = true;
        }
        assertTrue(reverted, "non-Drosera caller must revert");
    }
}

contract FuzzTest is TestBase {
    function testInsufficientSamplesDoNotTrigger() public {
        (SuspiciousOutflowAssetConversionTrap trap,,) = _deploy();
        bytes[] memory data = new bytes[](1);
        data[0] = trap.collect();
        (bool ok,) = trap.shouldRespond(data);
        assertFalse(ok, "insufficient samples");
    }

    function testPausedProtocolDoesNotRepeatTrigger() public {
        (SuspiciousOutflowAssetConversionTrap trap,, SuspiciousOutflowAssetConversionProtocolMock protocol) = _deploy();
        protocol.stageSuspiciousOutflow();
        protocol.pauseWithdrawals();
        bytes[] memory data = new bytes[](4);
        data[3] = trap.collect();
        vm.roll(block.number + 1);
        data[2] = trap.collect();
        vm.roll(block.number + 1);
        data[1] = trap.collect();
        vm.roll(block.number + 1);
        data[0] = trap.collect();
        (bool ok,) = trap.shouldRespond(data);
        assertFalse(ok, "already paused");
    }
}
