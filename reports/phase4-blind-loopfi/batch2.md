# Batch 2 — agents 04-06 (execution-trace, invariant, periphery)

## agent-04 (execution-trace)

FINDING | contract: CDPVault | function: liquidatePosition | bug_class: unit-mismatch-debt-accounting | group_key: CDPVault | liquidatePosition | unit-mismatch-debt-accounting
path: liquidator -> CDPVault.liquidatePosition -> pool.repayCreditAccount(debtData.debt - newDebt, profit, 0) in wad while lendCreditAccount recorded scaled units -> pool `_creditManagerDebt[].borrowed` drifts from real debt when pool underlying decimals != 18
proof: lendCreditAccount is called at line 1466 as `pool.lendCreditAccount(wmul(debtToIncrease, poolUnderlyingScale), creditor)` (scaled = wad*10^dec). Repay in modifyCollateralAndDebt uses `scaledRemainingDebt = wmul(debtData.debt - newDebt, poolUnderlyingScale)` (line 1498-1499). But liquidatePosition calls `pool.repayCreditAccount(debtData.debt - newDebt, profit, 0)` (line 1636) with unscaled wad, and liquidatePositionBadDebt calls `pool.repayCreditAccount(debtData.debt, profit, loss)` (line 1701) with unscaled wad. With poolUnderlyingScale=1e6 (USDC), borrow of 100e18 wad records borrowed += 100e6; a full liquidation repays borrowed -= 100e18, so `cmBorrowed` underflows or over-reduces by 1e12 factor. Pool creditManagerBorrowed() then misreports debt and debt-limit checks in lendCreditAccount (line 544) break.
description: The liquidation functions repay the pool in wad units, but borrowing records scaled units, so pool debt accounting breaks when the pool token does not use 18 decimals.
fix: Multiply the repay amount by poolUnderlyingScale before the repayCreditAccount call, as modifyCollateralAndDebt already does.

FINDING | contract: PositionAction | function: _repay | bug_class: wrong-approval-spender | group_key: PositionAction | _repay | wrong-approval-spender
path: user -> proxy delegatecall PositionAction.repay -> _repay approves `vault` for underlying -> CDPVault.modifyCollateralAndDebt -> poolUnderlying.safeTransferFrom(creditor, address(pool), ...) with spender = pool -> transfer reverts for missing pool allowance
proof: _repay sets `underlyingToken.forceApprove(address(vault), amount)` (line 3336). CDPVault.modifyCollateralAndDebt debt-decrease branch executes `poolUnderlying.safeTransferFrom(creditor, address(pool), scaledDebtDecrease)` (line 1478) where `creditor` is the proxy (address(this), line 3340). The ERC20 spender is `address(pool)`, not `vault`. Nothing in TransferAction or PositionAction grants the pool an allowance. The same wrong target appears in onCreditFlashLoan line 3157 (`forceApprove(address(leverParams.vault), subDebt + fee)`) and line 3183. The proxy therefore holds allowance to vault; pool.safeTransferFrom reverts with insufficient allowance.
description: The repay and leverage-out paths approve the vault, but the pool is the token spender, so the underlying pull reverts and no position can repay through the proxy.
fix: Approve `IPoolV3(vault.pool())` (the pool) instead of the vault before calling modifyCollateralAndDebt.

LEAD | contract: PositionAction | function: onCreditFlashLoan | bug_class: double-debt-reduction | group_key: PositionAction | onCreditFlashLoan | double-debt-reduction
code_smells: EXACT_IN branch first reduces debt by `subDebt` (line 3159-3165), then after the swap computes `residualAmount = swapAmountOut - subDebt` (line 3179) and calls modifyCollateralAndDebt again with `-toInt256(residualAmount)` (line 3184-3190) to reduce debt a second time. The second call reduces debt by the swap profit, not just interest, and skips a matching collateral delta, so the position debt can fall below `subDebt + fee`.
description: The EXACT_IN credit-flash callback reduces position debt by subDebt and then again by the residual swap profit, and I could not verify that the total stays limited to the intended repayment.

LEAD | contract: CDPVault | function: liquidatePosition | bug_class: wad-vs-scaled-profit-mint | group_key: CDPVault | liquidatePosition | wad-vs-scaled-profit-mint
code_smells: `IPoolV3Loop(address(pool)).mintProfit(penalty)` (line 1642) and the repayCreditAccount `profit` argument (line 1636) use wad values, while PoolV3.mintProfit does `_mint(treasury, amount)` and `_updateBaseInterest(expectedLiquidityDelta: amount)` in raw underlying units (lines 949-957). For a pool underlying with fewer than 18 decimals the minted profit and expected-liquidity delta are inflated by 10^(18-dec).
description: Liquidation passes wad penalty and profit into the pool mint routine, and the pool treats these as raw underlying, so profit shares are over-issued when the pool token is not 18 decimals.

LEAD | contract: CDPVault | function: liquidatePosition | bug_class: double-count-profit | group_key: CDPVault | liquidatePosition | double-count-profit
code_smells: The liquidator transfers `repayAmount - penalty` to the pool (line 1612) and then `repayCreditAccount(debtData.debt - newDebt, profit, 0)` is called; in the full-repay branch `profit = debtData.accruedInterest` (line 1621). The transferred amount already excludes the penalty, but profit is separately minted, so the pool may receive less underlying than the debt plus profit it credits.
description: Liquidation transfers principal minus penalty to the pool and then credits interest as minted profit, and I could not verify the pool stays solvent across the two accounting steps.

LEAD | contract: CDPVault | function: liquidatePositionBadDebt | bug_class: profit-loss-overlap | group_key: CDPVault | liquidatePositionBadDebt | profit-loss-overlap
code_smells: `loss = calcTotalDebt(debtData) - repayAmount` (line 1680) and `profit = repayAmount - debtData.debt` (line 1683) can both be non-zero when repayAmount sits between debt and total debt. `repayCreditAccount(debtData.debt, profit, loss)` (line 1701) passes both, and PoolV3 branches `if (profit > 0) mint else if (loss > 0) burn` (lines 593-596) so only profit is honoured and the loss is silently dropped.
description: The bad-debt liquidation can set both profit and loss, and the pool consumes only the profit branch, so the recorded loss is ignored.

LEAD | contract: PositionAction | function: multisend | bug_class: arbitrary-call | group_key: PositionAction | multisend | arbitrary-call
code_smells: `multisend` (line 2980) runs arbitrary `targets[i].call(data[i])` and optional delegatecall with no target allowlist; each call runs in the proxy context that holds position collateral and token approvals. A crafted call can move proxy-held tokens or call approve on arbitrary spending.
description: multisend lets the caller call any target with any data from the proxy, and I could not verify that a position owner cannot redirect proxy-held collateral or approvals.

## agent-05 (invariant)

FINDING | contract: PositionAction | function: decreaseLever | bug_class: fee-accounting-shortfall | group_key: PositionAction | decreaseLever | fee-accounting-shortfall
path: user -> PRBProxy.delegatecall decreaseLever -> flashlender.creditFlashLoan(self, subDebt) -> onCreditFlashLoan repays debt with (subDebt) then (swapAmountOut - subDebt), leaving exactly `subDebt` of underlying in `self` -> flashlender pulls `subDebt + fee` -> transferFrom reverts -> decreaseLever always reverts
proof: protocolFee>0 => fee=wmul(amount,protocolFee)>0. In onCreditFlashLoan (EXACT_IN, L3170-3191): approve(vault, subDebt+fee), repay -subDebt => self underlying=0; swap yields swapAmountOut; residual=swapAmountOut-subDebt repaid => self underlying=swapAmountOut-residual=subDebt; approve(flashlender, subDebt+fee) at L3218; creditFlashLoan L2280 transferFrom(self,pool,subDebt+fee) needs subDebt+fee but balance is subDebt => revert. EXACT_OUT (L3192-3216) ends with same `subDebt` balance and needs `subDebt+fee` => revert. `fee` is never subtracted from `residualAmount`. Compare increaseLever (L3126-3137) which borrows amount+fee via lendCreditAccount so repayment balances.
description: When protocolFee is greater than zero, decreaseLever repays the whole swap output as debt and reverts on the flash-loan repayment.
fix: Subtract fee from the residual: repay `swapAmountOut - subDebt - fee`, and keep `subDebt + fee` for the flashloan.

LEAD | contract: PositionAction | function: onFlashLoan | bug_class: callback-runs-on-shared-implementation | group_key: PositionAction | onFlashLoan | callback-runs-on-shared-implementation
code_smells: `self` is `immutable = address(this)` of the deployed implementation (L2777,L2819). increaseLever/decreaseLever call `flashlender.flashLoan(IERC3156FlashBorrower(self), ...)` (L3040,L3077) and `modifyPermission(position, self, true)` -- so the callback executes directly on the SHARED implementation, not the proxy, and transits tokens through it. The callbacks (L3092,L3144) have no `onlyDelegatecall` and no reentrancy guard; `msg.sender==flashlender` is the only check.
description: The flashloan callback runs on the shared implementation with transient user funds; I could not prove theft because swaps go to trusted routers and calls are atomic, but the custody/reentrancy surface is unverified.

LEAD | contract: SwapAction | function: swap | bug_class: exact-out-residual-mismatch | group_key: SwapAction | swap | exact-out-residual-mismatch
code_smells: L4145-4150 refunds `swapParams.limit - retAmount` only when `recipient != address(this)`. For PENDLE_IN under EXACT_OUT, `retAmount` is the LP-join output (L4356) while `limit` is `minOut`; the subtraction is not a true "max-in minus used-in" and can underflow (revert) or refund the wrong token/amount. KYBER is only routed for EXACT_IN (L4127) but EXACT_OUT falls to `else revert`.
description: The EXACT_OUT residual refund assumes `retAmount` is consumed input for every protocol, which does not hold for the Pendle join path.

LEAD | contract: SwapAction | function: transferAndSwap | bug_class: refund-to-wrong-party | group_key: SwapAction | transferAndSwap | refund-to-wrong-party
code_smells: For EXACT_OUT, L4099 pulls `swapParams.limit` (max-in) from `from`, then `swap` refunds the unused `limit - retAmount` to `recipient` or `residualRecipient` (L4146-4149), not back to `from`. If `from` is the payer and `recipient` is external, the payer's surplus leaves the contract.
description: An EXACT_OUT transferAndSwap can send the caller's unused input to a third-party recipient instead of the payer.

LEAD | contract: StakingLPEth | function: cooldownAssets | bug_class: truncating-cast | group_key: StakingLPEth | cooldownAssets | truncating-cast
code_smells: `cooldowns[msg.sender].underlyingAmount += uint152(assets)` (L1969,L1982) while the struct field `underlyingAmount` is `uint256` (L1883). The `uint152` cast silently truncates an `assets` value above 2^152 before adding.
description: A large cooldown amount is truncated by the uint152 cast and the recorded amount is then below what was withdrawn into the silo.

LEAD | contract: VaultRegistry | function: getUserTotalDebt | bug_class: understated-aggregate-debt | group_key: VaultRegistry | getUserTotalDebt | understated-aggregate-debt
code_smells: L2359 reads only `positions(user)` normal `debt` and sums it, ignoring accrued base interest and cumulative quota interest (`calcTotalDebt`/`virtualDebt`). Any consumer that treats this as a solvency/limit input underestimates real debt.
description: The aggregated user debt omits interest accrual, so the figure is lower than the protocol's actual claim on the user.

LEAD | contract: CDPVault | function: liquidatePosition | bug_class: penalty-mint-dedup | group_key: CDPVault | liquidatePosition | penalty-mint-dedup
code_smells: L1612-1642: the liquidator pays `repayAmount - penalty` to the pool (L1612) AND the same `penalty` again to the pool (L1641) then `mintProfit(penalty)` (L1642). Total pulled from the liquidator is `repayAmount`; the split between `repayCreditAccount(debt-newDebt, profit, 0)` (L1636) and the penalty mint must reconcile with `deltaDebt = wmul(repayAmount, liquidationPenalty)`. If `profit` (accruedInterest) plus minted penalty over/under-count, `totalDebt` and pool profit diverge.
description: The liquidation penalty is transferred twice from the liquidator and minted as pool profit; I could not fully reconcile the profit/totalDebt invariant.

LEAD | contract: PositionAction | function: increaseLever | bug_class: upfront-overwrite | group_key: PositionAction | increaseLever | upfront-overwrite
code_smells: L3107-3112: when `auxSwap.assetIn != 0`, `upFrontAmount` is overwritten with the decoded aux-swap return; if the aux swap output is less than the user's `upFrontAmount` actually transferred (L3030-3036), the difference silently stays in `self` or is miscounted as collateral.
description: The upfront amount for collateral accounting is replaced by the aux-swap output, which can differ from the tokens actually pulled from the user.

LEAD | contract: Locking | function: withdraw | bug_class: cooldown-bypass | group_key: Locking | withdraw | cooldown-bypass
code_smells: L2110-2118: when `cooldownPeriod == 0`, `withdraw` returns the full `deposits[msg.sender].amount`, ignoring any pending `cooldownAmount`. Owner lowering `cooldownPeriod` to 0 lets a user withdraw tokens that were mid-cooldown; `cooldownAmount` is only partially honored.
description: Setting the cooldown period to zero lets a user withdraw the full deposited balance during a pending cooldown.

LEAD | contract: PoolQuotaKeeperV3 | function: poolQuotaRevenue | bug_class: revenue-vs-debt-mismatch | group_key: PoolQuotaKeeperV3 | poolQuotaRevenue | revenue-vs-debt-mismatch
code_smells: L4952 computes quota revenue from `creditManagerBorrowed(creditManagers[token]) * rate`, while CDPVault updates quota revenue per position via `_calcQuotaRevenueChange` on each debt change (CDPVault L1527-1530,L1645). If per-position sums and the borrowed-based aggregate diverge, the pool's quota revenue/bookkeeping invariant breaks.
description: Global quota revenue is derived from credit-manager borrowed totals while position-level quota revenue updates separately; reconciliation is unverified.

## agent-06 (periphery)

FINDING | contract: RewardManager | function: _doTransferOutRewards | bug_class: broken-invariant-accounting | group_key: RewardManager | _doTransferOutRewards | broken-invariant-accounting
path: withdraw -> RewardManager.handleRewardsOnWithdraw -> _updateAndDistributeRewards -> _doTransferOutRewards -> `rewardState[tokens[i]].lastBalance -= rewardAmounts[i].Uint128()` while `//_transferOut` is commented out -> lastBalance drifts below the real vault balance -> next `_updateRewardIndex` computes `accrued = balanceOf(vault) - lastBalance` inflated by every prior payout -> phantom reward index -> later withdrawers accrue rewards that do not exist and the vault's reward-token balance is drained/over-promised.
proof: Vault holds 100 token X, totalShares=100, index=1e18. User A withdraws, rewardAmounts=10: accrued zeroed, lastBalance=100-10=90, but the 10 tokens stay in the vault (transfer commented at line 6214). Next block User B withdraws: `accrued = balanceOf(vault)=100 - lastBalance=90 = 10`, index += 10/totalShares, so B is credited for A's already-assigned 10. The invariant `lastBalance == balanceOf(vault)` breaks on the first withdraw and the gap compounds on each withdraw.
description: Reward payout leaves tokens in the vault but subtracts from lastBalance, so the next update counts paid rewards again and over-credits users.
fix: Transfer the reward tokens out in `_doTransferOutRewards` before subtracting from `lastBalance`, or do not subtract from `lastBalance` for tokens that stay in the vault.

FINDING | contract: PositionAction4626 | function: _onDecreaseLever | bug_class: token-amount-confusion | group_key: PositionAction4626 | _onDecreaseLever | token-amount-confusion
path: decreaseLever -> onCreditFlashLoan -> `_onDecreaseLever(leverParams, subCollateral)` returns underlying-asset amount, but the callback then treats it as the collateral (ERC4626 share) amount for the primary swap and residual math -> wrong swap input and wrong residual; in the auxAction branch `tokenOut` is overwritten with the whole proxy balance of the asset.
proof: `_onDecreaseLever` does `ICDPVault.withdraw(position, subCollateral)` then `IERC4626(collateralToken).redeem(withdrawnCollateral, this, this)` and returns the underlying `tokenOut`. In onCreditFlashLoan EXACT_IN branch `leverParams.primarySwap.amount = withdrawnCollateral` (=underlying, e.g. USDC 6-dec) and `residualAmount = swapAmountOut - subDebt`. `primarySwap.assetIn` is the collateral token (the ERC4626 share, 18-dec), so the swap is sized with the wrong token amount and the residual `safeTransfer` sends the wrong quantity. With an auxAction, `tokenOut = IERC20(asset).balanceOf(address(this))` includes any pre-existing asset balance on the proxy, not only the withdrawn amount.
description: ERC4626 decrease-lever returns underlying-token units but the flashloan callback uses them as share-token units, so swaps and residuals are sized wrong.
fix: Return the ERC4626 share amount withdrawn (before redeem) for the primary swap sizing, or convert the underlying amount back to shares explicitly.

FINDING | contract: SwapAction | function: pendleJoin | bug_class: unvalidated-swap-recipient | group_key: SwapAction | pendleJoin | unvalidated-swap-recipient
path: any funder of the proxy -> dexCall/swap with PENDLE_IN -> pendleJoin ignores user `amount` and sets `input.netTokenIn = balanceOf(this)` for tokenIn, and mints LP to the caller-supplied `recipient` -> a caller can sweep every tokenIn balance sitting on the proxy into a new LP position sent to themselves.
proof: In `pendleJoin` (line 4364) `input.netTokenIn = IERC20(input.tokenIn).balanceOf(address(this))` overrides the requested amount; the LP goes to `recipient` which flows straight from `swapParams.recipient`. `swap()` (line 4139) passes `swapParams.recipient` with no check it equals the proxy or caller. Because the proxy executes swaps via delegatecall, a user who calls a swap of X (or has residual X left on the proxy) loses the whole X balance when any later PENDLE_IN swap specifies tokenIn=X with recipient=attacker.
description: A Pendle join uses the proxy's whole input-token balance and mints LP to a caller-chosen recipient, so a caller can capture tokens left on the proxy.
fix: Use only the caller-specified `amount` for the swap input, and force `recipient` to the proxy (or the authenticated owner) for all swaps.

FINDING | contract: PositionAction | function: onCreditFlashLoan | bug_class: arbitrary-call | group_key: PositionAction | onCreditFlashLoan | arbitrary-call
path: any EOA -> Flashlender.creditFlashLoan(PositionAction(self), amount, data=attacker-chosen LeverParams) -> nonReentrant flashlender calls PositionAction.onCreditFlashLoan (only checks `msg.sender == flashlender`) -> `_onDecreaseLever` + `_delegateCall(swapAction.swap, attacker leverParams.primarySwap)` run against vault=attacker-chosen address -> attacker performs arbitrary delegatecalls/swaps in the PositionAction's context and can withdraw any position it has permission on.
proof: `onCreditFlashLoan` only gates `msg.sender == address(flashlender)` (line 3150); it never checks that the initiator is the proxy owner nor that the call arrived via an active `decreaseLever`. `LeverParams.vault` is attacker-set and only the outer `decreaseLever` applied `onlyRegisteredVault`; the callback uses it raw in `ICDPVault(leverParams.vault).modifyCollateralAndDebt` and `_onDecreaseLever`. A direct `flashlender.creditFlashLoan(self, 0, abi.encode(fakeLeverParams, 0, attacker))` reaches the callback and executes `swapAction.swap` with attacker-controlled `assetIn`/`recipient`. Any permission the proxy holds or any token it holds is exposed.
description: The credit-flashloan callback trusts calldata from anyone who calls the public flashlender, so a third party drives arbitrary swaps and collateral actions through the position proxy.
fix: Authenticate the flashloan initiator and require the call to originate from an in-flight `decreaseLever` (e.g. store expected params in transient storage and check `initiator`).

LEAD | contract: SwapAction | function: kyberSwap | bug_class: unchecked-external-call | group_key: SwapAction | kyberSwap | unchecked-external-call
code_smells: `kyberRouter.call(payload)` executes arbitrary calldata with a fresh `forceApprove(kyberRouter, amountIn)` in place; `abi.decode(result,(uint256))` trusts the router's return; no check that recipient is the proxy and no check of the output token.
description: A user-supplied Kyber payload is forwarded verbatim with unlimited approval to the router; whether a crafted payload can redirect approved tokens or return a spoofed amount is unverified.

LEAD | contract: PoolAction | function: updateLeverJoin | bug_class: index-offset-logic | group_key: PoolAction | updateLeverJoin | index-offset-logic
code_smells: `skipIndex` is only set when `assets[i] == poolToken` in the else-branch, but `assetIndex = i - (skipIndex?1:0)` is applied before the check; if `joinToken` or `upFrontToken` equals poolToken the offsets diverge from the actual `assetsIn` layout.
description: The BPT-skip offset in the join-parameter rewrite can misalign `assetsIn`/`maxAmountsIn` indices when the pool token or upfront token equal the join token; the exact misalignment is unverified.

LEAD | contract: SwapAction | function: balancerSwap | bug_class: limit-array-mismatch | group_key: SwapAction | balancerSwap | limit-array-mismatch
code_smells: `limits` array is length `pathLength+1` with only index 0 and `pathLength` set; intermediate assets get limit 0, relying on Balancer auto-calc; for EXACT_OUT `limits[0] = -amount` while `amountToApprove = limit`.
description: Balancer batch-swap limit handling depends on intermediate-asset auto-calculation semantics; whether a multihop EXACT_OUT can exit with a worse effective rate than `limit` intends is unverified.

LEAD | contract: RewardManagerAbstract | function: _distributeRewardsPrivate | bug_class: stale-share-balance | group_key: RewardManagerAbstract | _distributeRewardsPrivate | stale-share-balance
code_smells: `_updateAndDistributeRewards` calls `_updateAndDistributeRewardsForTwo(user, collateralAmountBefore)` before `_totalShares` is updated, and per-user shares are taken as `collateralAmountBefore` passed from the vault; the index is bumped using the old total.
description: Reward distribution orders the per-user snapshot against the total-shares update; whether a deposit/withdraw in the same block skews the index for that user is unverified.

LEAD | contract: PositionActionPendle | function: _onWithdraw | bug_class: zero-minout-exit | group_key: PositionActionPendle | _onWithdraw | zero-minout-exit
code_smells: exit `PoolActionParams` is built with `minOut: 0` and recipient `address(this)` then the returned amount is forwarded onward; no slippage floor on the Pendle exit.
description: Withdrawals that redeem Pendle LP set no minimum out, so a sandwich moves value out of the withdrawing user; whether the calling path supplies any lower bound downstream is unverified.

LEAD | contract: PositionAction | function: multisend | bug_class: unrestricted-delegatecall | group_key: PositionAction | multisend | unrestricted-delegatecall
code_smells: `multisend` loops over caller-supplied `targets`/`data`/`delegateCall` with no allow-list and is guarded only by `onlyDelegatecall`; via the proxy this lets a caller delegatecall arbitrary code in proxy context.
description: An unrestricted multi-target delegatecall in the proxy context may let a caller run arbitrary storage writes on the proxy; the caller-authentication boundary on the proxy entrypoint is unverified.

LEAD | contract: Math | function: wmul(int256) / sub / add | bug_class: unchecked-signed-math | group_key: Math | wmul | unchecked-signed-math
code_smells: `wmul(uint256,int256)` and `mul` run inside `unchecked`; `abs` of `int256.min` returns `int256.min` cast to uint256; `add`/`sub` overflow guards compare against x but not against int256 range on near-boundary y.
description: Signed helpers used by debt/collateral math rely on callers keeping values small; whether any caller can push inputs to int256 boundary to wrap a sign is unverified.
