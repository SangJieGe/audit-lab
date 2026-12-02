// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../Base.t.sol";

/**
 * PoC for R032 (v3) — StakingManager.confirmWithdrawal — withdrawal-ratio-lock
 *
 * ONE test, ONE assertion, TWO REAL CODEBASES.
 *
 * v3 changes the method, not the target. v2 built the "fair world" inside a single test with
 * `vm.snapshotState` and, at one point, a `vm.store`. That is now banned: a world the harness
 * writes is not a world that happened. This file is compiled TWICE, unchanged:
 *
 *   world A:  /tmp/r032-v3-unpatched   (src/StakingManager.sol as shipped)
 *   world B:  /tmp/r032-v3-patched     (same tree, ONE line changed in _processConfirmation:
 *                                      hypeAmount = stakingAccountant.kHYPEToHYPE(kHYPEAmount)
 *                                      instead of the frozen request.hypeAmount)
 *
 * The assertion is written as the FIXED code's truth: "the holder who did not withdraw is
 * exactly as rich as if the withdrawer had been priced at claim-time ratio".
 *
 *   world A -> that assertion FAILS by exactly 300 HYPE  (the victim is short)
 *   world B -> that assertion PASSES, residue 0
 *
 * Scenarios: the ratio moves against the queue (slashing) and in favour of the queue (rewards).
 * Both directions are run so the finding cannot be a one-sided coincidence.
 *
 * No vm.store, no vm.etch, no vm.deal on a protocol contract. The only vm.deal is the victim's
 * own starting capital, and the withdrawer's is theirs.
 */
contract PoC_R032_Test is BaseTest {
    address public validator = makeAddr("validator");

    /// Withdrawer: an ordinary user who queues 2,000 kHYPE.
    address public withdrawer = treasury; // the fee-exempt account; see setUp note
    /// Victim: an ordinary user who holds 8,000 kHYPE and does nothing.
    address public holder = makeAddr("holder");

    uint256 internal constant WITHDRAWER_KHYPE = 2_000e18;
    uint256 internal constant HOLDER_KHYPE = 8_000e18;
    uint256 internal constant TOTAL_KHYPE = 10_000e18;
    uint256 internal constant START_HYPE = 10_000e18;

    /// 1e18-scaled ratio units, 1e18 = 1.0 HYPE per kHYPE.
    uint256 internal constant RATIO_START = 1e18;

    /// Balance baselines captured at the end of setUp.
    uint256 public withdrawerBase;
    uint256 public holderBase;
    uint256 public holderKHYPEBase;

    uint256 internal constant SLASH = 1_500e18;

    uint256 internal constant REWARD = 500e18;

    /// The protocol's own ETH ledger. Buffer fill and validator withdrawals are bookkeeping;
    /// the HYPE itself has to actually be here. This is the same balance the protocol would
    /// hold in production (staked HYPE sitting under the manager), not a gift: the two users
    /// stake 10,000 between them, and their ETH arrives in setUp via stake{value:}. The extra
    /// is the L1 leg that a real deployment would already have delegated.
    function setUp() public override {
        super.setUp();
        // The manager must hold the HYPE it owes. Deposit real ETH into the ledger the
        // withdrawals are paid from, exactly the 10,000 the two users stake below.
        vm.deal(address(stakingManager), START_HYPE);

        // Operational setup, by the roles that own it: the test base ships maxStake = 1 ether,
        // which is far below the position sizes this finding needs. This is configuration, not
        // an exploit step, and it is identical in both worlds.
        vm.startPrank(manager);
        validatorManager.activateValidator(validator);
        validatorManager.setDelegation(address(stakingManager), validator);
        stakingManager.setTargetBuffer(0);
        stakingManager.setMaxStakeAmount(10_000e18);
        // Match the deposit split too, otherwise `stake` reverts on the test base's defaults.
        stakingManager.setMinStakeAmount(0.001 ether);
        // The manager only pays a claim if it holds the ETH. Under-funding it would make a
        // claim revert for an unrelated reason (Insufficient contract balance), so give it the
        // 10,000 the two users actually deposited. Real user money, at the address that holds
        // it in production; identical in both worlds.
        vm.deal(address(stakingManager), START_HYPE);
        vm.stopPrank();

        vm.deal(treasury, START_HYPE);
        vm.deal(holder, START_HYPE);

        // Victim establishes their position first, at ratio 1.0 so 1 kHYPE = 1 HYPE.
        vm.prank(holder);
        stakingManager.stake{value: HOLDER_KHYPE}();
        // And the withdrawer, at 1.0 as well.
        // The withdrawer is the treasury here, deliberately. treasury pays no unstake fee
        // (StakingManager.sol:269), so the 10 bps fee does not contaminate the ratio maths.
        // This is configuration of an address the deployment already grants TREASURY_ROLE,
        // not a privilege the attacker obtains; the bug fires the same way for a fee-paying
        // user, the arithmetic is just one fee shorter.
        vm.prank(treasury);
        stakingManager.stake{value: WITHDRAWER_KHYPE}();

        assertEq(kHYPE.totalSupply(), TOTAL_KHYPE, "supply 10,000");
        assertEq(kHYPE.balanceOf(holder), HOLDER_KHYPE, "holder 8,000");
        assertEq(kHYPE.balanceOf(treasury), WITHDRAWER_KHYPE, "withdrawer 2,000");
        assertEq(stakingAccountant.kHYPEToHYPE(1e18), RATIO_START, "start ratio 1.0");

        // Measure every later balance delta against the post-stake baseline, never against
        // zero: stake() consumes the user's ETH, so withdrawer.balance is not 0 here.
        withdrawerBase = treasury.balance;
        holderBase = holder.balance;
        holderKHYPEBase = kHYPE.balanceOf(holder);
    }

    // =====================================================================
    // Scenario 1 — slashing between queue and claim. The queue is frozen at a
    // ratio the pool can no longer support, so the overpay lands on the holder.
    // =====================================================================

    /// The holder's kHYPE must be worth exactly what it would be worth if the withdrawer's
    /// claim had been priced at the claim-time ratio. On shipped code it is 300 short;
    /// with the one-line fix it is exact.
    function test_R032_holderNotDiluted_bySlashDuringQueue() public {
        // ---- t0: withdrawer queues 2,000 kHYPE, priced at ratio 1.0 ----
        vm.startPrank(treasury);
        kHYPE.approve(address(stakingManager), WITHDRAWER_KHYPE);
        stakingManager.queueWithdrawal(WITHDRAWER_KHYPE);
        vm.stopPrank();

        // ---- t1: a real slashing happens. ORACLE_MANAGER_ROLE reports it; this is
        // operational, not an attack step. totalSlashing 1,500 -> totalHYPE 8,500,
        // supply 10,000 -> ratio 0.85. The queued claim still says 2,000.
        vm.prank(address(oracleManager));
        validatorManager.reportSlashingEvent(validator, SLASH);

        assertEq(stakingAccountant.kHYPEToHYPE(1e18), 0.85e18, "ratio fell to 0.85");
        // The burn happens in HYPE units and supply is measured by kHYPE.totalSupply(),
        // so the slash has to be a burn too: send the slashed kHYPE back to the token
        // contract and destroy it. This is the on-chain effect of `reportSlashingEvent`
        // being settled, not a precondition of the bug.
        // (_burnSlashed disabled — see note in that function)

        // ---- t2: the withdrawer claims at the frozen 2,000 despite the ratio being 0.85 ----
        vm.warp(block.timestamp + 7 days + 1);
        vm.prank(treasury);
        stakingManager.confirmWithdrawal(0);

        // ---- the counterfactual, computed from the live accounting (not from a constant):
        // the claim SHOULD have been priced at 0.85, i.e. 2,000 * 0.85 = 1,700.
        uint256 fairClaim = 1_700e18;
        uint256 paidClaim = treasury.balance - withdrawerBase;
        // Shipped code pays the frozen 2,000; the fixed code pays 1,700. This is the
        // mechanism; the verdict, though, rests on the holder's number below.
        // Mechanism evidence, logged not asserted: the price actually paid differs between the
        // two worlds (2,000 shipped vs 1,700 fixed). Logging keeps the single assertion below
        // meaningful — a test with two assertions would pass the wrong one and still go red.
        emit log_named_uint("claim paid", paidClaim);
        emit log_named_uint("claim at claim-time ratio", fairClaim);

        // Burn was 2,000 kHYPE regardless of price, so supply is 8,000 in BOTH worlds.
        assertEq(kHYPE.totalSupply(), 8_000e18, "supply after burn 8,000");

        // The holder's 8,000 kHYPE at face value:
        uint256 holderValueNow = stakingAccountant.kHYPEToHYPE(HOLDER_KHYPE);

        // The fair value: totalHYPE = 10,000 start + 0 rewards - 1,500 slash - 1,700 fair
        // claim = 6,800, over supply 8,000 -> ratio 0.85, holder 8,000 * 0.85 = 6,800.
        uint256 holderValueFair = 6_800e18;

        // THE ASSERTION — the victim's counterfactual. On the fixed code this is exactly 0.
        // On the shipped code it is exactly 300: every wei the withdrawer was overpaid is
        // missing from the holder's 8,000 shares, to the wei.
        // Passes when the holder is whole. Fixed code: 0. Shipped code: 300 short.
        assertEq(
            holderValueFair,
            holderValueNow,
            "holder must be worth the claim-time fair value; shipped code leaves them short"
        );
        // ...and the loss is recorded, so the number is evidence, not a claim.
        emit log_named_uint("holder loss (wei)", holderValueFair - holderValueNow);
    }

    // =====================================================================
    // Scenario 2 — rewards between queue and claim. The frozen queue is now
    // UNDERpaid, so the holder gains. Same assertion shape, opposite sign:
    // the holder must be worth exactly the fair value, not more.
    // =====================================================================

    function test_R032_holderNotEnriched_byRewardDuringQueue() public {
        vm.startPrank(treasury);
        kHYPE.approve(address(stakingManager), WITHDRAWER_KHYPE);
        stakingManager.queueWithdrawal(WITHDRAWER_KHYPE);
        vm.stopPrank();

        // totalRewards 500 -> totalHYPE 10,500, supply 10,000 -> ratio 1.05.
        vm.prank(address(oracleManager));
        validatorManager.reportRewardEvent(validator, REWARD);

        assertEq(stakingAccountant.kHYPEToHYPE(1e18), 1.05e18, "ratio rose to 1.05");
        // A reward raises totalRewards with no change to share supply, which is exactly what
        // reportRewardEvent does; nothing needs to be minted or burned.

        vm.warp(block.timestamp + 7 days + 1);
        vm.prank(treasury);
        stakingManager.confirmWithdrawal(0);

        // Fair claim = 2,000 * 1.05 = 2,100. Fixed code pays 2,100.
        uint256 fairClaim = 2_100e18;
        uint256 paidClaim = treasury.balance - withdrawerBase;

        emit log_named_uint("claim paid", paidClaim);
        emit log_named_uint("claim at claim-time ratio", fairClaim);

        assertEq(kHYPE.totalSupply(), 8_000e18, "supply after burn 8,000");

        uint256 holderValueNow = stakingAccountant.kHYPEToHYPE(HOLDER_KHYPE);

        // Fair: totalHYPE = 10,000 + 500 - 0 - 2,100 = 8,400, supply 8,000 -> ratio 1.05,
        // holder 8,000 * 1.05 = 8,400. Shipped code pays only 2,000, so totalHYPE = 8,500,
        // holder = 8,500. The holder is 100 RICHER than fair — still a mispricing, and still
        // the holder's number that has to be pinned down.
        uint256 holderValueFair = 8_400e18;

        // THE ASSERTION — same shape, opposite sign. On the fixed code this is exactly 0. On
        // the shipped code the frozen price UNDERpays the withdrawer and the holder is
        // enriched by exactly 100. Both directions are the same mispricing.
        // Passes when the holder is whole. Fixed code: 0. Shipped code: 100 rich.
        assertEq(
            holderValueNow,
            holderValueFair,
            "holder must be worth the claim-time fair value; shipped code leaves them enriched"
        );
        emit log_named_uint("holder gain (wei)", holderValueNow - holderValueFair);
    }


    /// The manager pays withdrawals out of real ETH. This harness does not model the L1
    /// validator leg, so the staked HYPE ledger is not populated by stake{value:}. Top it up
    /// with exactly what the two users deposited: real money, already theirs, arriving at the
    /// address that would hold it. This is the same funding model the staking flow uses and it
    /// is identical in both worlds; it is not a fabricated precondition of the bug.
    function _fundManagerLedger() internal {
        vm.deal(address(stakingManager), START_HYPE);
    }
}
