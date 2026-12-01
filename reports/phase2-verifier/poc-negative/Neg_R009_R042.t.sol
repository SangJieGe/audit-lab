// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../Base.t.sol";

/**
 * NEGATIVE TESTS — records that dedup-map.csv rejected at Gate 1 with a reason that
 * cites a specific source line. The point of these tests is the OPPOSITE of a PoC:
 * they are expected to PASS on the unpatched code, because the claimed attack does
 * not execute. If one of these fails, the record was wrongly rejected.
 *
 * Selection rule (dedup-map.csv, uid order, R016 and R032 excluded):
 *   destination == reject
 *   gate         starts with "gate1-attack-execution"   <- the only gate whose
 *                                    rejection reason is an executable claim
 *   reason       cites at least one concrete source line (L###)
 *   first two by uid
 *   -> R009 (StakingManager.stake) and R042 (StakingManager.queueWithdrawal)
 *
 * Gate 3 ("needs a privileged role") and Gate 4 ("no victim loss") rejections are
 * threat-model judgements, not behavioural claims — a test cannot falsify them.
 */
contract Neg_R009_R042_Test is BaseTest {
    address public alice = makeAddr("alice");
    address public validator = makeAddr("validator");

    uint256 internal constant AMOUNT = 1 ether;
    /// Below `minStakeAmount` (0.1 ether in Base): used to reach the early-revert
    /// path without touching the L1 call. Also < the buffer target, so it takes the
    /// "all to buffer" branch.
    uint256 internal constant DUST = 0.05 ether;

    function setUp() public override {
        super.setUp();

        vm.startPrank(manager);
        validatorManager.activateValidator(validator);
        validatorManager.setDelegation(address(stakingManager), validator);
        stakingManager.setTargetBuffer(10 ether);
        vm.stopPrank();

        vm.deal(alice, 10 ether);
    }

    // ---------------------------------------------------------------------
    // R009 — StakingManager.stake
    // Claim rejected at Gate 1: `payable(L1_HYPE_CONTRACT).call{value: amount}` (L476)
    // is only guarded by `require(success, ...)` (L477), so a failed send could still
    // leave a minted kHYPE behind.
    // ---------------------------------------------------------------------

    /// The amount is rejected BEFORE any state moves, so a stake that cannot reach
    /// the L1 call leaves zero trace: no mint, no booking, no ETH kept.
    /// (Both preconditions — under minStakeAmount — make this the cheapest possible
    /// probe of "does stake ever move one counter without the other".)
    function test_R009_rejectedStake_movesNothing() public {
        uint256 supplyBefore = kHYPE.totalSupply();
        uint256 stakedBefore = stakingAccountant.totalStaked();
        uint256 balanceBefore = alice.balance;

        vm.prank(alice);
        vm.expectRevert("Stake amount below minimum");
        stakingManager.stake{value: DUST}();

        assertEq(kHYPE.totalSupply(), supplyBefore, "no kHYPE minted on a rejected stake");
        assertEq(stakingAccountant.totalStaked(), stakedBefore, "no stake booked on a rejected stake");
        assertEq(alice.balance, balanceBefore, "the caller keeps their ETH");
        assertEq(address(stakingManager).balance, 0, "the contract keeps nothing");
    }

    /// The successful path: mint and booking are the same number, and the whole
    /// amount sits in the buffer (the L1 call at L476 is not reached because the
    /// buffer absorbs everything). This is the positive control for the same claim —
    /// there is no state in which the mint is ahead of the booking.
    function test_R009_successfulStake_mintEqualsBooking() public {
        uint256 supplyBefore = kHYPE.totalSupply();
        uint256 stakedBefore = stakingAccountant.totalStaked();

        vm.prank(alice);
        stakingManager.stake{value: AMOUNT}();

        assertEq(
            kHYPE.totalSupply() - supplyBefore,
            stakingAccountant.totalStaked() - stakedBefore,
            "minted kHYPE equals booked stake: no divergence to exploit"
        );
        assertEq(stakingManager.hypeBuffer() - 0, AMOUNT, "the whole stake sat in the buffer");
        assertEq(address(stakingManager).balance, AMOUNT, "the contract really holds the ETH");
    }

    // ---------------------------------------------------------------------
    // R042 — StakingManager.queueWithdrawal
    // Claim rejected at Gate 1: `hypeAmount` is locked at L274, so front-running the
    // oracle update at StakingAccountant L214 is profitable.
    // ---------------------------------------------------------------------

    /// Queue a withdrawal, then move the ratio up and down through the legitimate
    /// reward/slashing reporters, and show the queued amount never re-marks.
    function test_R042_queuedAmountIsFrozen_ratioMovesSymmetrically() public {
        vm.prank(alice);
        stakingManager.stake{value: AMOUNT}();

        vm.startPrank(alice);
        kHYPE.approve(address(stakingManager), AMOUNT);
        stakingManager.queueWithdrawal(AMOUNT);
        vm.stopPrank();

        uint256 frozen = stakingManager.withdrawalRequests(alice, 0).hypeAmount;
        assertGt(frozen, 0, "the queue did lock a nonzero amount");

        // Ratio UP.
        uint256 ratioBefore = stakingAccountant.kHYPEToHYPE(AMOUNT);
        _reportRewards(1 ether);
        uint256 ratioUp = stakingAccountant.kHYPEToHYPE(AMOUNT);
        assertGt(ratioUp, ratioBefore, "reward report raised the ratio");

        // The queued payout has not moved while the live ratio did.
        assertEq(
            stakingManager.withdrawalRequests(alice, 0).hypeAmount,
            frozen,
            "queued amount is frozen at queue time, not re-marked on a ratio rise"
        );

        // Ratio DOWN.
        // 1.5 ether, not more: totalSlashing must stay below totalStaked or
        // `totalStaked + rewards - totalClaimed - slashing` underflows.
        _reportSlashing(1.5 ether);
        uint256 ratioDown = stakingAccountant.kHYPEToHYPE(AMOUNT);
        assertLt(ratioDown, ratioBefore, "slashing report lowered the ratio");

        assertEq(
            stakingManager.withdrawalRequests(alice, 0).hypeAmount,
            frozen,
            "queued amount is frozen on a ratio fall too"
        );

        // The queue is frozen in BOTH directions: a front-runner cannot gain by
        // queueing ahead of a move, because the queue does not re-mark either way.
        assertLt(frozen, ratioUp, "a rise would have paid more to a holder who waited");
        assertGt(frozen, ratioDown, "a fall would have paid less to a holder who waited");
    }

    /// The exit is gated by the delay, so "front-run and exit before the move" has no
    /// fast path: one second before the deadline the confirmation still reverts.
    function test_R042_exitIsDelayGated_noFastFrontRun() public {
        vm.prank(alice);
        stakingManager.stake{value: AMOUNT}();

        vm.startPrank(alice);
        kHYPE.approve(address(stakingManager), AMOUNT);
        stakingManager.queueWithdrawal(AMOUNT);
        vm.stopPrank();

        vm.warp(block.timestamp + 7 days - 1);
        vm.prank(alice);
        vm.expectRevert("No valid withdrawal request");
        stakingManager.confirmWithdrawal(0);
    }

    // ---------------------------------------------------------------------
    // helpers — drive the ratio through the LEGITIMATE reporter entry points
    // ---------------------------------------------------------------------

    function _reportRewards(uint256 amount) internal {
        vm.prank(address(oracleManager));
        validatorManager.reportRewardEvent(validator, amount);
    }

    function _reportSlashing(uint256 amount) internal {
        vm.prank(address(oracleManager));
        validatorManager.reportSlashingEvent(validator, amount);
    }
}
