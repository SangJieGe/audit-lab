# Batch 5 — agent-13 (quantity-conservation) [NEW ROLE]

## agent-13 (quantity-conservation)

FINDING | contract: SwapAction | function: swap | bug_class: quantity-conservation | group_key: SwapAction | swap | quantity-conservation
path: src/proxy/SwapAction.sol
proof: For EXACT_OUT with recipient != address(this), line 4147/4149 executes IERC20(assetIn).safeTransfer(residualRecipient/recipient, swapParams.limit - retAmount). retAmount for EXACT_OUT is the absolute net amount pulled from sender (abs of delta[pathLength]). If retAmount > limit, limit - retAmount underflows and the whole swap reverts; the residual logic refunds limit - retAmount from the contract's own balance, not what was actually transferred in for from != address(this), where only swapParams.limit was transferred in (line 4100). The residual is computed against a contract-balance assumption and can drain pre-existing balances or underflow.
description: Residual refund subtracts router return from user-supplied limit and pays from contract balance, so totals do not reconcile.
fix: Refund the actual balance delta of assetIn measured before and after the swap to the residual recipient.

FINDING | contract: SwapAction | function: pendleJoin | bug_class: quantity-conservation | group_key: SwapAction | pendleJoin | quantity-conservation
path: src/proxy/SwapAction.sol
proof: Line 4365 sets input.netTokenIn = IERC20(input.tokenIn).balanceOf(address(this)) - it uses the proxy's entire token balance, ignoring the swapParams.amount actually transferred in for this swap. In transferAndSwap with from != address(this) only swapParams.amount is pulled in (line 4100), but pendleJoin then approves and spends balanceOf(address(this)), which includes any residual tokens from prior operations or other users' pending flows in the shared proxy. This over-spends relative to the intended amount.
description: Pendle join spends the contract's full token balance instead of the requested amount, consuming unrelated funds.
fix: Approve and pass swapParams.amount (or the measured incoming delta) to the Pendle router, not the whole balance.

FINDING | contract: PoolAction | function: updateLeverJoin | bug_class: quantity-conservation | group_key: PoolAction | updateLeverJoin | quantity-conservation
path: src/proxy/PoolAction.sol
proof: Lines 3686-3703 iterate assets but maintain assetIndex = i - (skipIndex ? 1 : 0) only decrementing after the BPT token is seen in the else branch (line 3695). If joinToken or upFrontToken equals an asset that appears before the BPT token, assetsIn[assetIndex] and maxAmountsIn[i] are written at two different indices (assetsIn indexed by assetIndex, maxAmountsIn by i). assetsIn (passed to Balancer as exact amounts) has length assets.length - 1 (BPT excluded) while maxAmountsIn has length assets.length. Writing assetsIn[i] when the BPT token is at index 0 (skipIndex still false) writes out of the intended mapping and can set the wrong asset's join amount.
description: Join amount arrays are indexed inconsistently when BPT position shifts, writing wrong asset amounts.
fix: Build assetsIn and maxAmountsIn from a single explicit mapping of asset index to join-token index.

LEAD | contract: CDPVault | function: liquidatePosition | bug_class: quantity-conservation | group_key: CDPVault | liquidatePosition | quantity-conservation
path: src/CDPVault.sol
proof: Lines 1673-1684: takeCollateral = wdiv(repayAmount, discountedPrice), then if (takeCollateral < position.collateral) ..., then unconditionally takeCollateral = position.collateral; repayAmount = wmul(takeCollateral, discountedPrice); loss = calcTotalDebt(debtData) - repayAmount; if (repayAmount > debtData.debt) profit = repayAmount - debtData.debt. Because takeCollateral is forced to full position, repayAmount is recomputed from full collateral; loss is computed against total debt. Confirm partial-liquidation entry is not silently escalated to full collateral seizure and that loss/profit cannot both be nonzero or double-count quota interest.
description: Liquidation overwrites takeCollateral with full position and recomputes repay, risking over-seizure or mis-accounted profit/loss.

LEAD | contract: CDPVault | function: calcDecrease | bug_class: quantity-conservation | group_key: CDPVault | calcDecrease | quantity-conservation
path: src/CDPVault.sol
proof: In partial repayment, quota interest handling sets profit += amountToRepay then amountToRepay = 0 and newCumulativeQuotaInterest = cumulativeQuotaInterest - quotaInterestPaid. When the payment only partially covers quota interest, the full paid amount is credited to profit while debt principal is reduced by 0, so pool receives profit but debt reduction and quota-interest-remaining bookkeeping may not conserve: paid quota interest reduces cumulativeQuotaInterest but also inflates profit, counting the same tokens once toward pool revenue and once toward accrued-interest balance.
description: Partial quota-interest repayment credits full amount to profit and shrinks accrued interest, risking double counting of the same tokens.

LEAD | contract: RewardManager | function: _updateRewardIndex | bug_class: quantity-conservation | group_key: RewardManager | _updateRewardIndex | quantity-conservation
path: src/pendle-rewards/RewardManager.sol
proof: Line 6183 uint256 accrued = IERC20(tokens[i]).balanceOf(vault) - lastBalance is unchecked subtraction on a live balance; if the vault's token balance decreases (someone transfers out, or a reward token equals collateral and is withdrawn) accrued underflows. Also _doTransferOutRewards decrements rewardState[token].lastBalance per user (6213) while _updateRewardIndex sets lastBalance = lastBalance + accrued using raw balance delta; interleaving can desync index accounting so total distributed exceeds accrued.
description: Reward index uses raw balance delta minus stored balance, so any balance decrease breaks conservation of reward accounting.

LEAD | contract: PositionAction4626 | function: _onDecreaseLever | bug_class: quantity-conservation | group_key: PositionAction4626 | _onDecreaseLever | quantity-conservation
path: src/proxy/PositionAction4626.sol
proof: Line 3945 after aux exit sets tokenOut = IERC20(asset()).balanceOf(address(this)), taking the proxy's entire asset balance rather than the amount attributable to this position's redemption. If the shared proxy holds residual underlying from other operations, the returned tokenOut overstates the decrease-lever output, which feeds repay/swap sizing and can make the proxy spend unrelated tokens.
description: Decrease-lever reports the whole contract token balance as output, overstating funds for this position.

LEAD | contract: PoolV3 | function: _withdraw | bug_class: quantity-conservation | group_key: PoolV3 | _withdraw | quantity-conservation
path: src/PoolV3.sol
proof: _withdraw computes assetsSent and in unchecked sends assetsSent - amountToUser to treasury when assetsSent > amountToUser. Confirm assetsSent is derived from actual balance decrease and not a cached expected value; verify amountToUser is capped at the user's redeemable and the leftover goes to treasury, not a stale accumulator.
description: Withdraw splits actual vs requested assets for treasury fee and relies on unchecked math; verify no under-payout.
