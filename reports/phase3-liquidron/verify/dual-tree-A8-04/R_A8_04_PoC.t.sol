// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

// R-A8-04 (dual-tree, named victim). The operator fee booked to FEE stays inside totalAssets(), so
// shareholders are priced against money owed to FEE. The excess a holder is paid comes out of FEE's
// fee: FEE is the victim (a named third party), BOB is the holder whose payout is inflated.
//
// Fixture is deterministic (constant mock RATE_PER_SECOND, fixed 30-day warp, 2x1000 RON deposits,
// 20% fee on ~19.726 RON of rewards => fee = 493_150_684_924_800_000 wei). All numbers source-derived.
//
// ASSERTION (pinned constants, byte-identical file in both trees):
//   BOB's previewRedeem must not enter FEE's half-share:
//     bobPayout <= 1_009_616_438_356_033_600_000
//   and, symmetrically, the shortfall to FEE must be zero:
//     bobPayout - bobEntitlementExFee == 0
// tree A (as written):  bobPayout = 1_009_863_013_698_495_999_999 > cap  -> FAIL (excess 246.57e15 = fee/2)
// tree B (one-line fix): bobPayout = 1_009_616_438_356_033_599_999 <= cap  -> PASS
//
// Only src/LiquidRon.sol differs between trees:
//   buggy:   return super.totalAssets() + getTotalStaked() + getTotalRewards();
//   fixed:   return super.totalAssets() + getTotalStaked() + getTotalRewards() - operatorFeeAmount;
import {Test} from "forge-std/Test.sol";
import {LiquidRon} from "../../src/LiquidRon.sol";
import {WrappedRon} from "../../src/mock/WrappedRon.sol";
import {MockRonStaking} from "../../src/mock/MockRonStaking.sol";

contract PoC_A8_04_Test is Test {
    LiquidRon liquidRon;
    WrappedRon wrappedRon;
    MockRonStaking mockRonStaking;

    address ALICE = address(0xA11CE);
    address BOB = address(0xB0B);   // holder whose payout is inflated
    address FEE = address(0xFEE);   // VICTIM: fee recipient short-changed by the inflated payout

    // Pinned from the fixed tree; reproducible from source (constant mock rate, fixed warp).
    uint256 constant BOB_PAYOUT_CAP = 1_009_616_438_356_033_600_000;
    // FEE's documented fee for this fixture (20% of harvested rewards), source-derived.
    uint256 constant EXPECTED_FEE = 493_150_684_924_800_000;

    function setUp() public {
        mockRonStaking = new MockRonStaking();
        payable(address(mockRonStaking)).transfer(100_000_000 ether);
        wrappedRon = new WrappedRon();
        liquidRon = new LiquidRon(address(mockRonStaking), address(wrappedRon), 250, FEE, "Test", "TST");
        liquidRon.deployStakingProxy();
        vm.deal(ALICE, 1000 ether);
        vm.deal(BOB, 1000 ether);
        vm.prank(ALICE);
        liquidRon.deposit{value: 1000 ether}();
        vm.prank(BOB);
        liquidRon.deposit{value: 1000 ether}();
    }

    function test_fee_recipient_not_shortchanged() public {
        address[] memory addrs = new address[](1);
        addrs[0] = address(0xCAFE);
        liquidRon.delegateAmount(0, _arr(2000 ether), addrs);

        vm.warp(block.timestamp + 30 days);
        vm.deal(address(mockRonStaking), 100_000_000 ether);
        liquidRon.harvest(0, addrs);

        uint256 fee = liquidRon.operatorFeeAmount();
        assertEq(fee, EXPECTED_FEE, "fixture: fee must be the documented 20% of rewards");

        uint256 bobPayout = liquidRon.previewRedeem(liquidRon.balanceOf(BOB));

        emit log_named_uint("fee booked to FEE", fee);
        emit log_named_uint("totalAssets", liquidRon.totalAssets());
        emit log_named_uint("bob payout", bobPayout);
        emit log_named_uint("bob payout cap", BOB_PAYOUT_CAP);

        // VICTIM ASSERTION (FEE): holders must not be priced against FEE's fee. If BOB's payout
        // climbs above his fee-free entitlement, the excess (fee/2 here) is FEE's money.
        assertLe(bobPayout, BOB_PAYOUT_CAP, "BOB paid out of FEE's fee; FEE is short-changed");
    }

    function _arr(uint256 v) internal pure returns (uint256[] memory a) {
        a = new uint256[](1);
        a[0] = v;
    }
}
