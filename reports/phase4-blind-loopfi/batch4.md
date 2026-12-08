# Batch 4 — agents 10-12 (numerical-gap, trust-gap, flow-gap)

## agent-10 (numerical-gap)

LEAD | contract: BalancerOracle | function: update | bug_class: rounding-direction | group_key: BalancerOracle | update | rounding-direction
code_smells: `wpow(int256 val, int256 weights[i])` returns int256 cast straight to uint256; ln+exp evaluation has its own error and rounds either direction, so indivPi sits just under or just over WAD^w. totalPi multiplies these errors over all tokens and currentPrice=wmul(totalPi,invariant)/totalSupply inherits them with no padding or safety margin.
description: The weighted-geometric price multiplies floating approximations of x^w and rounds with no bias control; whether the error can exceed a safe bound is unverified.

LEAD | contract: CDPVault | function: _modifyPosition | bug_class: unit-mismatch | group_key: CDPVault | _modifyPosition | unit-mismatch
code_smells: _modifyPosition calls rewardController.handleActionAfter(owner, position.debt) and _handleTokenRewards passes collateralBefore to rewardManager; position.debt is normalized wad debt but the lending pool and ChefIncentivesController rate rewards on underlying-token balances.
description: Reward accounting feeds wad-normalized debt into a controller expecting underlying-token units; non-18-decimal underlying would scale reward weights by the wrong power of ten.

LEAD | contract: RewardManager | function: _updateRewardIndex | bug_class: precision-truncation | group_key: RewardManager | _updateRewardIndex | precision-truncation
code_smells: `index += accrued.divDown(totalShares)` is floored, stored in uint128; lastBalance advances by full accrued while per-share index advances only by the floor, leaking dust that stays in lastBalance and is never claimable.
description: Each block update floors the per-share index but records the full reward balance, so small rewards leak as permanently stranded dust.

LEAD | contract: CDPVault | function: liquidatePositionBadDebt | bug_class: unit-mismatch | group_key: CDPVault | liquidatePositionBadDebt | unit-mismatch
code_smells: calls IPoolV3(pool).updateQuotaRevenue(quotaRevenueChange) with the raw wad change, while every other call site passes wmul(poolUnderlyingScale, quotaRevenueChange) (see line 1528).
description: This path sends an unscaled wad quota-revenue delta to the pool unlike the scaled calls elsewhere; non-18-decimal underlying corrupts quota revenue on the bad-debt path.

LEAD | contract: PoolAction | function: _balancerExit | bug_class: index-arithmetic | group_key: PoolAction | _balancerExit | index-arithmetic
code_smells: loop `for (i=0; i<=tmpOutIndex; i++) if (assets[i]==bpt) tmpOutIndex++;` mutates its own bound; if bpt sits at or before outIndex each pass can push the bound past the array, reverting out of bounds and reading the wrong balanceBefore index.
description: The BPT-skip loop mutates tmpOutIndex while comparing against it and can index out of range or the wrong token.

## agent-11 (trust-gap)

FINDING | contract: CDPVault | function: liquidatePosition | bug_class: missing-oracle-status-check | group_key: CDPVault | liquidatePosition | missing-oracle-status-check
path: liquidator -> CDPVault.liquidatePosition -> spotPrice() calls oracle.spot() but never checks oracle.getStatus() -> liquidation runs on a stale/zeroed or unvalidated price -> attacker liquidates healthy positions at a bad price or drains collateral
proof: spotPrice() returns oracle.spot(address(token)) only; IOracle exposes getStatus(token) yet no liquidate path calls it. ChainlinkOracle._fetchAndValidate reads updatedAt but ignores answeredInRound/roundId, so a stale round passing block.timestamp-updatedAt<=stalePeriod is accepted; a fallback feed returning answer>0 during an outage also passes. CDPVault uses only spotPrice_==0 as a guard; _isCollateralized at line 1608 trusts the same unguarded price.
description: A liquidator calls liquidatePosition on a healthy position while the oracle price is stale, and the vault accepts the bad price because it never checks getStatus.
fix: Require oracle.getStatus(address(token)) to be true before any liquidation or solvency check.

FINDING | contract: CDPVault | function: liquidatePosition | bug_class: penalty-credited-as-debt-not-minted | group_key: CDPVault | liquidatePosition | penalty-credited-as-debt-not-minted
path: liquidator -> liquidatePosition -> transfers penalty of underlying to pool -> mintProfit(penalty) -> but position debt is reduced by deltaDebt=repayAmount*liquidationPenalty while pool credit is repaid only debtData.debt-newDebt; the penalty cash is double-counted against pool accounting
proof: line 1612 safeTransferFrom(msg.sender,pool,repayAmount-penalty); line 1636 repayCreditAccount(debtData.debt-newDebt,profit,0); line 1641 safeTransferFrom(msg.sender,pool,penalty); line 1642 mintProfit(penalty). The penalty inflow is relabelled as freshly minted profit, so mintProfit increases pool balance without a matching liability reduction, letting treasury claim value already received as repayment.
description: A liquidator pays penalty tokens the vault then reports as minted profit, so the pool books the same cash as both repayment and profit.
fix: Send the penalty to treasury directly instead of mintProfit on cash already transferred into the pool.

FINDING | contract: PositionAction | function: onCreditFlashLoan | bug_class: unvalidated-initiator-callback | group_key: PositionAction | onCreditFlashLoan | unvalidated-initiator-callback
path: flashlender -> creditFlashLoan -> receiver.onCreditFlashLoan -> only msg.sender==flashlender checked, initiator ignored -> callback trusts leverParams/vault/position fully from data and calls vault.modifyCollateralAndDebt with delegatecall context
proof: onCreditFlashLoan(address /*initiator*/, uint256 /*amount*/, uint256 fee, bytes calldata data) at line 3144 discards initiator and amount; it approves leverParams.vault and calls modifyCollateralAndDebt(leverParams.position, address(this), address(this), 0, -subDebt). Flashlender.creditFlashLoan passes msg.sender as initiator and never validates the borrower. Any address can call flashlender.creditFlashLoan(proxy, amount, data) where data targets an arbitrary vault/position the proxy has permission on.
description: A caller passes forged data to the credit flash callback, and the proxy applies debt changes to whatever position and vault the data names.
fix: Verify msg.sender is the proxy's own recorded flash initiator, or bind vault and position to the proxy owner, not the untrusted data.

LEAD | contract: PositionAction | function: increaseLever | bug_class: permission-reset-on-revert | group_key: PositionAction | increaseLever | permission-reset-on-revert
code_smells: modifyPermission(position,self,true) at 3039 followed by flashLoan then modifyPermission(...,false) at 3046; onFlashLoan never checks msg.sender==self, so any contract calling flashlender with the proxy as receiver triggers onFlashLoan with attacker-chosen data.
description: The proxy grants itself position permission around a flash loan whose callback accepts attacker-chosen data; abuse by a nested flash borrow unverified.

LEAD | contract: PositionAction | function: onFlashLoan | bug_class: delegatecall-arbitrary-swap-args | group_key: PositionAction | onFlashLoan | delegatecall-arbitrary-swap-args
code_smells: _delegateCall(address(swapAction), abi.encodeWithSelector(swapAction.swap.selector, leverParams.auxSwap)) and primarySwap run in the proxy's context with fully attacker-controlled SwapParams.args; SwapAction does not appear to re-validate assetIn/recipient against the proxy on every protocol branch.
description: Attacker-controlled swap args reach SwapAction through delegatecall; whether a hostile protocol/args can move proxy-held tokens to an arbitrary recipient before debt is repaid is unverified.

LEAD | contract: ChainlinkOracle | function: _fetchAndValidate | bug_class: incomplete-chainlink-validation | group_key: ChainlinkOracle | _fetchAndValidate | incomplete-chainlink-validation
code_smells: only answer>0 && block.timestamp-updatedAt<=stalePeriod is checked; answeredInRound>=roundId and min/max answer bounds are ignored, and setOracles sets aggregatorScale per token without divisibility checks.
description: Chainlink round completeness and sanity bounds are not validated, so a deprecated/partial round with a positive answer can price collateral.

LEAD | contract: PendleLPOracle | function: spot | bug_class: twap-window-trust | group_key: PendleLPOracle | spot | twap-window-trust
code_smells: market.getLpToAssetRate(twapWindow) and _validatePtOracle depend on a constructor-fixed twapWindow and ptOracle with no bounds (could be 0 or very short); _validatePtOracle returns isValid defaulting false only on revert.
description: The Pendle LP price trusts a fixed TWAP window and PT oracle configured at deployment; a zero/very short window permits single-block price manipulation.

## agent-12 (flow-gap)

FINDING | contract: Locking | function: cooldown | bug_class: cooldown-reinit-double-count | group_key: Locking | cooldown | cooldown-reinit-double-count
path: user -> deposit(N) -> cooldown() -> deposits[user].cooldownAmount += amount AND deposits[user].amount not decremented -> second cooldown() again adds full amount -> withdrawal path pays cooldownAmount twice
proof: cooldown() sets cooldownAmount += amount and records cooldownStart=block.timestamp but does not reduce deposits[msg.sender].amount. If a user deposits 100 and calls cooldown() twice, cooldownAmount accumulates to 200 while held tokens are 100; the final withdraw reads cooldownAmount (200) and reverts against a 100 balance (DoS) or, after a top-up, pays the user for tokens never locked a second time.
description: A user calls cooldown twice and inflates cooldownAmount above the real deposit, so withdrawal reverts or overpays.
fix: Decrement deposits[msg.sender].amount on cooldown and set cooldownAmount to the locked sum, not increment it.

LEAD | contract: PositionAction | function: increaseLever | bug_class: permission-leak-on-revert | group_key: PositionAction | increaseLever | permission-leak-on-revert
code_smells: modifyPermission(position,self,true) at 3039 before flashLoan at 3040, matching false at 3046; any revert inside flashLoan/callback/modifyCollateralAndDebt rolls back the whole tx, so no leak persists on revert.
description: Grant/revoke bracket the flash loan in one tx; a revert unwinds both, so no leak persists. Noted as verified-safe.

LEAD | contract: PositionAction | function: decreaseLever | bug_class: permission-residue-success-path | group_key: PositionAction | decreaseLever | permission-residue-success-path
code_smells: decreaseLever sets modifyPermission(true) (3064) then creditFlashLoan (3077) then modifyPermission(false) (3083); if the flash lender re-enters with a nested position, the revoke can clear permission the inner call still needs.
description: Bracketed grant/revoke can collide if flashlender re-enters with a nested position; single-callback assumption unverified.

LEAD | contract: RewardManager | function: _updateRewardIndex | bug_class: lastBalance-underflow-flow | group_key: RewardManager | _updateRewardIndex | lastBalance-underflow-flow
code_smells: accrued=IERC20(tokens[i]).balanceOf(vault)-lastBalance (6183) and lastBalance-=rewardAmounts[i] (6213) assume the vault's token balance only grows; if reward tokens leave vault (or a reward token is also underlying and withdrawn), balanceOf drops below lastBalance and the subtraction underflows, bricking claims.
description: Reward accounting trusts vault token balance monotonicity; any outflow path makes accrued/lastBalance underflow and blocks claims.

LEAD | contract: SwapAction | function: swap | bug_class: residual-refund-misattribution | group_key: SwapAction | swap | residual-refund-misattribution
code_smells: EXACT_OUT residual refund safeTransfer(assetIn,residualRecipient,limit-retAmount) (4145-4150) fires only when recipient!=address(this); when recipient==this (internal lever path) no refund is sent and leftover assetIn stays in the proxy; combined with transferAndSwap pulling swapParams.limit (4099) a user over-sends and residual is stranded in the shared proxy.
description: EXACT_OUT swap into self leaves residual assetIn in the shared proxy; multi-user delegatecall may let a later caller consume it.

LEAD | contract: PoolQuotaKeeperV3 | function: updateRates | bug_class: quota-revenue-stale-between-epochs | group_key: PoolQuotaKeeperV3 | updateRates | quota-revenue-stale-between-epochs
code_smells: setQuotaRevenue is pushed only inside updateRates (5025) once per epoch; between epochs quotaRevenue stays stale while cumulativeIndex advances, and a mid-epoch setCreditManager without a rate update makes pool revenue use a stale/zero borrowed amount.
description: Quota revenue recomputed only on epoch update; mid-epoch setCreditManager or borrow changes let pool revenue drift from real quota interest.
