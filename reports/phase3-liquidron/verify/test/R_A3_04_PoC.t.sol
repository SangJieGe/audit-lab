// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A3-04 — LiquidProxy.harvest deposits the proxy's ENTIRE native balance to the vault as
// reward. Any RON sitting in the proxy (a direct send to its open receive(), or the undelegated
// principal mid-flight) is swept up and, worse, had operatorFee charged on it.
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A3_04_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);
    address STRANGER = address(0xBAD);

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, address(this), "Test", "TST");
        liquidRon.deployStakingProxy();
        vm.deal(ALICE, 1000 ether);
        vm.prank(ALICE);
        liquidRon.deposit{value: 1000 ether}();
    }

    function test_stray_ron_charged_as_reward() public {
        address proxy = liquidRon.stakingProxies(0);
        // A stray 1000 RON lands in the proxy's open receive() (not a staking reward).
        vm.deal(STRANGER, 1000 ether);
        vm.prank(STRANGER);
        (bool ok,) = payable(proxy).call{value: 1000 ether}("");
        assertTrue(ok, "stray send failed");
        assertEq(liquidRon.operatorFeeAmount(), 0, "setup: no fee booked yet");

        // Operator harvests. There are no real rewards; the whole proxy balance is swept.
        liquidRon.harvest(0, new address[](0));

        // No reward was earned, so the operator fee must stay zero.
        assertEq(liquidRon.operatorFeeAmount(), 0, "operator fee charged on non-reward RON");
    }
}
