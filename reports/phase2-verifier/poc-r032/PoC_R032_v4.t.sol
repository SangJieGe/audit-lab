// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "../Base.t.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

/**
 * PoC for R032 (v4) — StakingManager: withdrawal priced at the queue-time ratio.
 *
 * WHY v4 EXISTS. v3 got the mechanism and the arithmetic right but ran on fake money: it
 * `vm.deal`-ed the protocol contract (StakingManager) so that a claim would have ETH to pay
 * out, and it made the withdrawer the treasury address to dodge the unstake fee. Both are
 * disqualified:
 *
 *   - funding a protocol contract with a cheatcode is not funding it. The ETH has to come
 *     from users, through `stake{value:}`, and stay in the contract. v4 does that and asserts
 *     it (`assertEq(address(stakingManager).balance, TOTAL_STAKE)`) before anything else.
 *   - the withdrawer is an ordinary account with no role. It pays the 10 bps fee like anyone.
 *
 * The only `vm.deal` calls left are on the two users' own EOAs, giving them starting capital.
 * That is allowed by the phase-2 rules ("the attacker's reasonable starting capital, stated")
 * and is disclosed at each call site.
 *
 * HOW THE EXPECTED VALUE IS OBTAINED (no hardcoded constants).
 * Each test runs a baseline in the SAME test, on the SAME balance sheet:
 *
 *   1. record the holder's kHYPE and the pool BEFORE any withdrawal is confirmed;
 *   2. confirm the queued withdrawal;
 *   3. compute the holder's value from the live accountant:
 *          value = kHYPEToHYPE(holderShares)
 *      and the counterfactual "what the holder should be worth if the withdrawer had been
 *      priced at the claim-time ratio":
 *          fair  = (poolBefore - fairClaimPre) * holderShares / supplyAfter
 *      where poolBefore is read from the accountant's own inputs and fairClaimPre is priced
 *      from the ratio read live at confirm time.
 *
 *   4. THE ASSERTION: value == fair. One assertion, identical text in both scenarios, and the
 *      test file is byte-identical between the two code trees.
 *
 *   unpatched   -> assertion FAILS, and the delta is the victim's loss (exact wei)
 *   patched     -> assertion PASSES, delta 0
 *
 * Two directions are run so the finding cannot be a one-sided artefact:
 *   test_R032_holderNotDiluted_bySlash  (ratio falls between queue and claim)
 *   test_R032_holderNotEnriched_byReward (ratio rises between queue and claim)
 *
 * NOTHING is asserted against a literal expectation. The only numbers written by hand are the
 * position sizes and the economic events themselves (slash 1500, reward 500), which are the
 * scenario, not the answer.
 */
contract PoC_R032_Test is BaseTest {
    address public validator = makeAddr("validator");

    /// Ordinary users. No role on any contract.
    address public withdrawer = makeAddr("r032-withdrawer");
    address public holder = makeAddr("r032-holder");

    uint256 internal constant WITHDRAWER_HYPE = 2_000e18;
    uint256 internal constant HOLDER_HYPE = 8_000e18;
    uint256 internal constant TOTAL_STAKE = 10_000e18;

    uint256 internal constant SLASH = 1_500e18;
    uint256 internal constant REWARD = 500e18;

    function setUp() public override {
        super.setUp();

        // Configuration, by the roles that own it, identical in both worlds. maxStake in the
        // test base is 1 ether, far below the position sizes; stakingLimit (10,000) would
        // otherwise reject the second deposit. targetBuffer is set to the full stake so every
        // deposited HYPE stays in this contract as real, spendable exit liquidity - which is
        // exactly the balance the protocol holds in production for withdrawals.
        vm.startPrank(manager);
        validatorManager.activateValidator(validator);
        validatorManager.setDelegation(address(stakingManager), validator);
        stakingManager.setTargetBuffer(TOTAL_STAKE);
        // Order matters: setMaxStakeAmount requires maxStake <= stakingLimit, so raise the
        // limit first, then the per-deposit cap.
        stakingManager.setStakingLimit(20_000e18);
        stakingManager.setMinStakeAmount(0.001 ether);
        stakingManager.setMaxStakeAmount(9_000e18);
        vm.stopPrank();

        // The only cheatcode funding in this file: the two users' own starting capital.
        vm.deal(holder, HOLDER_HYPE);
        vm.deal(withdrawer, WITHDRAWER_HYPE);

        // Real deposits. The ETH moves out of the users' accounts, into the contract, and stays
        // there (targetBuffer == full stake), so the contract's balance is user money, not a gift.
        vm.prank(holder);
        stakingManager.stake{value: HOLDER_HYPE}();
        vm.prank(withdrawer);
        stakingManager.stake{value: WITHDRAWER_HYPE}();

        // THE FUNDING ASSERTION: the contract holds exactly what the users deposited.
        assertEq(address(stakingManager).balance, TOTAL_STAKE, "contract must hold user ETH only");
        assertEq(holder.balance, 0, "holder spent everything");
        assertEq(withdrawer.balance, 0, "withdrawer spent everything");

        assertEq(kHYPE.totalSupply(), TOTAL_STAKE, "supply 10,000");
        assertEq(kHYPE.balanceOf(holder), HOLDER_HYPE, "holder 8,000");
        assertEq(kHYPE.balanceOf(withdrawer), WITHDRAWER_HYPE, "withdrawer 2,000");
        assertEq(stakingAccountant.kHYPEToHYPE(1e18), 1e18, "start ratio 1.0");

        // The fee the withdrawer will pay is whatever the contract says it is; read it, do not
        // assume 10. Logged so the arithmetic in the comments can be checked against reality.
        emit log_named_uint("unstakeFeeRate (bps)", stakingManager.unstakeFeeRate());
    }

    // =====================================================================
    // Shared machinery
    // =====================================================================

    /// @dev kHYPE the withdrawer is about to burn, i.e. requested minus the fee the contract
    ///      charges *this* account. Read from the contract, not assumed.
    function _postFeeKHYPE(uint256 requested) internal view returns (uint256) {
        uint256 fee = Math.mulDiv(requested, stakingManager.unstakeFeeRate(), stakingManager.BASIS_POINTS());
        return requested - fee;
    }

    /// @dev The pool the accountant prices shares against, recomputed from its own public
    ///      inputs. This is *not* a copy of the ratio; it is the numerator, so a change in
    ///      supply or in the claim record shows up here.
    function _pool() internal view returns (uint256) {
        return
            stakingAccountant.totalStaked() +
            validatorManager.totalRewards() -
            stakingAccountant.totalClaimed() -
            validatorManager.totalSlashing();
    }

    function _queue(uint256 requested) internal {
        vm.startPrank(withdrawer);
        kHYPE.approve(address(stakingManager), requested);
        stakingManager.queueWithdrawal(requested);
        vm.stopPrank();
    }

    function _confirm() internal {
        vm.warp(block.timestamp + 7 days + 1);
        vm.prank(withdrawer);
        stakingManager.confirmWithdrawal(0);
    }

    // =====================================================================
    // Scenario 1 — slashing between queue and claim.
    // =====================================================================

    function test_R032_holderNotDiluted_bySlash() public {
        _queue(WITHDRAWER_HYPE);

        // State immediately before the claim, with the ratio already moved.
        vm.prank(address(oracleManager));
        validatorManager.reportSlashingEvent(validator, SLASH);

        uint256 poolBefore = _pool();
        uint256 supplyBefore = kHYPE.totalSupply();
        uint256 holderShares = kHYPE.balanceOf(holder);

        // The withdrawer's claim, if it were priced at the claim-time ratio. Burned shares are
        // fixed by the queue (post-fee kHYPE), so supply after is known before the claim.
        uint256 burnKHYPE = _postFeeKHYPE(WITHDRAWER_HYPE);
        uint256 supplyAfter = supplyBefore - burnKHYPE;
        uint256 fairClaim = Math.mulDiv(poolBefore, burnKHYPE, supplyBefore);

        _confirm();

        // The holder's value, from the live accountant.
        uint256 holderValue = stakingAccountant.kHYPEToHYPE(holderShares);

        // Counterfactual: the same pool minus what the claim *should* have cost, spread over
        // the same remaining shares.
        uint256 holderFair = Math.mulDiv(poolBefore - fairClaim, holderShares, supplyAfter);

        emit log_named_uint("claim actually booked", stakingAccountant.totalClaimed());
        emit log_named_uint("claim at claim-time ratio", fairClaim);
        emit log_named_uint("holder value", holderValue);
        emit log_named_uint("holder fair value", holderFair);

        assertEq(holderValue, holderFair, "holder must be worth the claim-time fair value");
    }

    // =====================================================================
    // Scenario 2 — rewards between queue and claim.
    // =====================================================================

    function test_R032_holderNotEnriched_byReward() public {
        _queue(WITHDRAWER_HYPE);

        vm.prank(address(oracleManager));
        validatorManager.reportRewardEvent(validator, REWARD);

        uint256 poolBefore = _pool();
        uint256 supplyBefore = kHYPE.totalSupply();
        uint256 holderShares = kHYPE.balanceOf(holder);

        uint256 burnKHYPE = _postFeeKHYPE(WITHDRAWER_HYPE);
        uint256 supplyAfter = supplyBefore - burnKHYPE;
        uint256 fairClaim = Math.mulDiv(poolBefore, burnKHYPE, supplyBefore);

        _confirm();

        uint256 holderValue = stakingAccountant.kHYPEToHYPE(holderShares);
        uint256 holderFair = Math.mulDiv(poolBefore - fairClaim, holderShares, supplyAfter);

        emit log_named_uint("claim actually booked", stakingAccountant.totalClaimed());
        emit log_named_uint("claim at claim-time ratio", fairClaim);
        emit log_named_uint("holder value", holderValue);
        emit log_named_uint("holder fair value", holderFair);

        assertEq(holderValue, holderFair, "holder must be worth the claim-time fair value");
    }
}
