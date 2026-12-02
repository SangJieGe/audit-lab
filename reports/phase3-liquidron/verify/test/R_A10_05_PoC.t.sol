// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A10-05 — a claiming withdrawal epoch is paid out of the vault's liquid balance while
// totalAssets() prices it on staked assets the vault does not hold. The finalise prints a
// payout that the liquid balance cannot cover, and the claimer's WRON->RON redeem drains the
// shared balance dry. The vault is used both as the exit liquidity and as the accountable
// balance, so a second live holder cannot be paid.
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A10_05_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);
    address BOB = address(0xB0B);

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, address(this), "Test", "TST");
        liquidRon.deployStakingProxy();

        vm.deal(ALICE, 1000 ether);
        vm.deal(BOB, 2000 ether);
        vm.prank(ALICE);
        liquidRon.deposit{value: 1000 ether}();
        vm.prank(BOB);
        liquidRon.deposit{value: 2000 ether}();
    }

    function test_second_exit_paid_from_shared_balance() public {
        // Live holders: ALICE 1000 RON, BOB 2000 RON.
        assertEq(liquidRon.getAssetsInVault(), 3000 ether, "setup: 3000 RON of deposits");
        assertEq(liquidRon.totalSupply(), 3000 ether, "setup: 3000 shares");

        // ALICE exits her whole position through the finalise+claim path.
        uint256 aShares = liquidRon.balanceOf(ALICE);
        vm.prank(ALICE);
        liquidRon.requestWithdrawal(aShares);
        liquidRon.finaliseRonRewardsForEpoch();
        vm.warp(block.timestamp + 3 days + 1);
        vm.prank(ALICE);
        liquidRon.redeem(0);
        emit log_named_uint("ALICE paid", ALICE.balance);
        assertGe(ALICE.balance, 1000 ether, "ALICE not paid");

        // BOB is still a live holder of 2000 shares. His exit must also pay, from his own
        // backing, not from whatever ALICE left behind.
        uint256 bShares = liquidRon.balanceOf(BOB);
        vm.prank(BOB);
        liquidRon.requestWithdrawal(bShares);
        liquidRon.finaliseRonRewardsForEpoch();
        vm.warp(block.timestamp + 3 days + 1);
        uint256 before = BOB.balance;
        vm.prank(BOB);
        liquidRon.redeem(1);
        emit log_named_uint("BOB paid", BOB.balance - before);

        // BOB deposited 2000 RON; the vault must still be able to pay it.
        assertGe(BOB.balance - before, 2000 ether, "BOB's backing was drained by the shared balance");
    }
}
