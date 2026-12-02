// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A2-01 — LiquidRon.onlyOperator bricks every onlyOperator function for operators.
// Independent copy of the project's documented test setup (test/LiquidRon.t.sol).
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A2_01_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address OPERATOR = address(0xA11CE);

    address[] consensusAddrs = [
        0xF000000000000000000000000000000000000001,
        0xf000000000000000000000000000000000000002,
        0xf000000000000000000000000000000000000003,
        0xF000000000000000000000000000000000000004,
        0xf000000000000000000000000000000000000005
    ];

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, address(this), "Test", "TST");
        liquidRon.deployStakingProxy();
    }

    function callHarvest(address caller) external {
        vm.prank(caller);
        liquidRon.harvest(0, consensusAddrs);
    }

    // UNPATCHED: registered operator is rejected by the inverted guard.
    // PATCHED: same call reaches harvest() and succeeds (0 rewards are fine).
    function test_operator_can_harvest() public {
        liquidRon.updateOperator(OPERATOR, true);
        assertTrue(liquidRon.operator(OPERATOR), "setup: operator registered");

        this.callHarvest(OPERATOR);
    }
}
