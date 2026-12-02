// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A5-03 — finaliseRonRewardsForEpoch prices locked shares on illiquid staked assets,
// so the transfer of `assets` to escrow reverts and the epoch can never be finalised.
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A5_03_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);
    address[] consensusAddrs = [0xF000000000000000000000000000000000000001];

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

    function test_finalise_succeeds_for_pending_withdrawal() public {
        // Operator stakes the whole idle balance (documented flow).
        uint256 bal = liquidRon.getAssetsInVault();
        address[] memory addrs = new address[](1);
        addrs[0] = consensusAddrs[0];
        liquidRon.delegateAmount(0, _one(bal), addrs);
        assertEq(liquidRon.getAssetsInVault(), 0, "setup: vault holds no liquid WRON");

        // ALICE requests her withdrawal of the whole position.
        uint256 shares = liquidRon.balanceOf(ALICE);
        vm.prank(ALICE);
        liquidRon.requestWithdrawal(shares);

        // Staking protocol unbonding delay before finalise can settle.
        vm.warp(block.timestamp + 3 days + 1);

        // The epoch must be finalisable so pending withdrawers can be paid.
        liquidRon.finaliseRonRewardsForEpoch();

        // And ALICE must then be able to claim her assets.
        uint256 before = ALICE.balance;
        vm.prank(ALICE);
        liquidRon.redeem(0);
        assertGe(ALICE.balance - before, 1000 ether, "withdrawer not paid");
    }

    function _one(uint256 x) internal pure returns (uint256[] memory a) {
        a = new uint256[](1);
        a[0] = x;
    }
}
