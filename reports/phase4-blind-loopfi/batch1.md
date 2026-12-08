# Batch 1 — agents 01-03 (math-precision, access-control, economic-security)

## agent-01 (math-precision)

FINDING | contract: PoolV3 | function: repayCreditAccount | bug_class: share-price-formula-truncation | group_key: PoolV3 | repayCreditAccount | share-price-formula-truncation
path: src/PoolV3.sol `repayCreditAccount` (L593-621), `_convertToShares`/`_convertToAssets` (L474-484), `mintProfit` (L949)
proof: `_convertToShares(assets)` returns `assets` and `_convertToAssets(shares)` returns `shares` verbatim (L474-484); profit path mints `_mint(treasury, _convertToShares(profit))` = `profit` shares (L594); withdrawal fee is diverted to treasury as `assetsSent - amountToUser` (L466) yet share supply never grows by fee, and base interest accrues in `expectedLiquidity` (L692, L717) while share supply is unchanged; so one share redeems for >1 underlying over time while deposit mints 1 share per unit at par.
description: The pool mints and burns shares 1:1 with underlying regardless of accrued interest and fees, so LP share price never rises and every depositor can drain the accrued yield once by depositing then withdrawing.
fix: Replace the identity conversion with the real `mulDiv(totalAssets(), totalSupply())` formulas and add virtual shares to keep deposit/withdraw round-trips lossless.

LEAD | contract: CDPVault | function: borrow | bug_class: interest-unit-mismatch | group_key: CDPVault | borrow | interest-unit-mismatch
code_smells: position.debt stored in wad (L1465, L1273), but base interest is applied by `pool.baseInterestIndex()` on pool-underlying units and `calcDecrease` mixes `INDEX_PRECISION` (L1070) with wad debt
description: Debt principal is scaled by `poolUnderlyingScale` when borrowing yet accrue via the pool index, so interest on positions with underlying decimals != 18 drifts from what the pool expects LPs to earn.

LEAD | contract: CDPVault | function: _getQuotedTokensData | bug_class: unsafe-narrowing-cast | group_key: CDPVault | _getQuotedTokensData | unsafe-narrowing-cast
code_smells: `uint96(cdd.debt)` at L1561, `uint128(cumulativeQuotaInterest - quotaInterestPaid)` at L1756
description: Quota interest casts `debt` (uint256 wad) down to uint96; a position above 2^96 wad (~7.9e28) silently wraps and under-reports quota interest.

LEAD | contract: PoolV3 | function: updateQuotaRevenue | bug_class: quota-revenue-truncation | group_key: PoolV3 | updateQuotaRevenue | quota-revenue-truncation
code_smells: `_quotaRevenue = newQuotaRevenue.toUint96()` at L777, applied after `_calcQuotaRevenueChange` scaled by `poolUnderlyingScale` (L1528)
description: Quota revenue stored in uint96 silently truncates for high-decimal underlying or large debt, so accrued LP revenue is lost on write.

LEAD | contract: PositionAction | function: onFlashLoan | bug_class: leverage-collateral-dust-mismatch | group_key: PositionAction | onFlashLoan | leverage-collateral-dust-mismatch
code_smells: `addDebt = amount + fee` in underlying scale (L3126) but `collateral` from `_onIncreaseLever` in wad (L3123, L2574); both passed as `toInt256` to `modifyCollateralAndDebt` (L3129-3135)
description: When vault collateral decimals exceed underlying decimals, leverage deposits a wad collateral amount against a token-scale debt, skewing the borrow/collateral ratio the vault's `_isCollateralized` check then evaluates.

LEAD | contract: PositionActionPendle | function: _onIncreaseLever | bug_class: balance-sweep-overcredit | group_key: PositionActionPendle | _onIncreaseLever | balance-sweep-overcredit
code_smells: `addCollateralAmount = token().balanceOf(address(this))` at L2574 counts pre-existing proxy balance, not just the lever proceeds
description: Leverage deposits the proxy's entire collateral-token balance as new collateral, so any collateral stranded on the proxy from a prior call inflates collateral and lets the opener borrow more.

LEAD | contract: PositionActionPendle | function: _onWithdraw | bug_class: zero-slippage-exit | group_key: PositionActionPendle | _onWithdraw | zero-slippage-exit
code_smells: `minOut: 0` in `PoolActionParams` at L2540, `recipient: address(this)`, delegated `poolAction.exit`
description: The Pendle collateral exit forwards `minOut: 0` to the router, so a sandwich sets the exit price and the caller loses collateral value on withdraw.

LEAD | contract: CDPVault | function: liquidatePosition | bug_class: rounding-dust-drain | group_key: CDPVault | liquidatePosition | rounding-dust-drain
code_smells: `takeCollateral = wdiv(repayAmount, discountedPrice)` (L1602) vs `deltaDebt = wmul(repayAmount, liquidationPenalty)` (L1603); `penalty = wmul(repayAmount, WAD - liquidationPenalty)` (L1604)
description: Repay-to-collateral uses wdiv (round down) while debt reduction uses wmul (round down), so repeated tiny liquidations leave residual debt dust and drain collateral slightly faster than debt each loop.

LEAD | contract: PoolV3 | function: lendCreditAccount | bug_class: uint128-truncation | group_key: PoolV3 | lendCreditAccount | uint128-truncation
code_smells: `borrowedAmount.toUint128()` at L539 before the `borrowedAmount == 0` check at L544
description: A borrow above type(uint128).max reverts in SafeCast rather than being caught, blocking large loans; verify no path relies on the post-cast zero check.

LEAD | contract: CDPVault | function: modifyCollateralAndDebt | bug_class: collateralization-unchecked-on-decrease | group_key: CDPVault | modifyCollateralAndDebt | collateralization-unchecked-on-decrease
code_smells: safety check gated on `(deltaDebt > 0 || deltaCollateral < 0)` at L1522-1525; repay-only branch (`deltaDebt < 0, deltaCollateral == 0`) skips `_isCollateralized`
description: A repay-only modification recomputes debt and profit but skips the collateralization check; confirm the index refresh cannot leave a stale `collateralValue` that later liquidation misreads.

## agent-02 (access-control)

FINDING | contract: SwapAction | function: swap | bug_class: missing-access-control | group_key: SwapAction | swap | missing-access-control
path: attacker -> SwapAction.swap(swapParams) (public, no onlyDelegatecall, no msg.sender==self check) -> balancerSwap/uniV3Swap/kyberSwap run with FundManagement.sender=address(this), recipient=swapParams.recipient -> any token balance held by the executing account is swapped and sent to attacker-chosen recipient
proof: `swap` at line 4108 is `public` with only a deadline check; `balancerSwap` (line 4276) sets `sender: address(this)` and `recipient: payable(recipient)` from caller input; compare `multisend` which carries `onlyDelegatecall` (line 2980) -- `swap`, `transferAndSwap`, `exit`, `join` do not. When reached via delegatecall the `address(this)` is the user proxy, so a user's own funds are only exposed through their own proxy; the concrete danger is the direct-call/residual-balance case and the absence of a `recipient == self` binding, so this is raised to a FINDING only for the residual/dust path: tokens that land in the SwapAction or a proxy (leftover from EXACT_OUT residual at line 4147) can be swept by anyone to any address.
description: Attacker calls public swap with a chosen recipient and sweeps any token balance the executing account holds.
fix: Add onlyDelegatecall to swap/transferAndSwap/join/exit and bind swapParams.recipient to address(this) for internal use.

LEAD | contract: PositionAction20 (Base PositionAction) | function: _onWithdraw / _borrow | bug_class: arbitrary-recipient-of-position-funds | group_key: PositionAction | _borrow | arbitrary-recipient-of-position-funds
code_smells: `_borrow` (line 3287) does `modifyCollateralAndDebt(position, address(this), address(this), 0, +amount)` then `underlyingToken.safeTransferFrom(address(this), creditParams.creditor, amount)` -- the borrowed underlying goes to `creditParams.creditor`, an arbitrary caller-supplied address, gated only by `hasPermission(position, proxy)`; `_onWithdraw` in the Yearn variant (line 3856) calls `ICDPVault(vault).withdraw(address(this), amount)` and ignores the `position` argument, so it moves the proxy-owned position instead of the intended one.
description: A caller who controls a permitted proxy routes a position's borrowed funds to any creditor address; Yearn withdraw targets address(this) not the passed position -- impact depends on whether proxies are ever set as permanent agents.

LEAD | contract: PositionAction | function: decreaseLever / increaseLever | bug_class: permission-clobber | group_key: PositionAction | decreaseLever | permission-clobber
code_smells: Both levers do `IPermission(vault).modifyPermission(leverParams.position, self, true)` before the flash loan and `modifyPermission(leverParams.position, self, false)` after (lines 3039/3064 and the matching `false`). `self` is the immutable implementation address set in the constructor (`address(this)` at deploy time), not the proxy. Any pre-existing permanent grant of the implementation as an agent on that position is silently revoked after every lever.
description: Lever actions unconditionally revoke the implementation's agent permission on the position afterward, dropping a pre-existing grant the user may rely on; verify no flow depends on a persistent grant.

LEAD | contract: Flashlender | function: flashLoan / creditFlashLoan | bug_class: permissionless-callback-to-arbitrary-target | group_key: Flashlender | creditFlashLoan | permissionless-callback-to-arbitrary-target
code_smells: Both entry points are permissionless; `creditFlashLoan` mints credit to `receiver` via `pool.lendCreditAccount(amount, address(receiver))` and then calls `receiver.onCreditFlashLoan(msg.sender, amount, fee, data)` with attacker-controlled `data`. `onCreditFlashLoan`/`onFlashLoan` in the actions check only `msg.sender == flashlender` (line 3099 / 3205) and never bind `initiator`. Safety rests entirely on `CDPVault.modifyCollateralAndDebt` re-checking `hasPermission(position, self)` inside the callback.
description: Flashlender calls a caller-named receiver's callback with caller-controlled data; the callback must never trust initiator -- verify every onXFlashLoan path re-derives authority and that no position has a standing impl grant.

LEAD | contract: CDPVault | function: deposit / withdraw | bug_class: owner-vs-collateralizer-param-confusion | group_key: CDPVault | withdraw | owner-vs-collateralizer-param-confusion
code_smells: `withdraw(address to, uint256 amount)` (line 1255) sets `owner: to` and `collateralizer: msg.sender`; `modifyCollateralAndDebt` sends withdrawn collateral to `token.safeTransfer(collateralizer, amount)` (line 1513) while the permission check is against `owner`. A permitted agent therefore always receives the withdrawn collateral to itself, and can pick `to` among any position it is permitted for. `deposit` mirrors this with `collateralizer: msg.sender`, which is permission-free (self) and lets anyone credit any `to`.
description: withdraw routes owner collateral to msg.sender while deposit lets anyone credit an arbitrary owner; confirm the delegation contract intends agents to pull collateral to themselves.

LEAD | contract: ChainlinkOracle | function: _authorizeUpgrade / initialize | bug_class: upgrade-and-reinit-guard | group_key: ChainlinkOracle | _authorizeUpgrade | upgrade-and-reinit-guard
code_smells: `_authorizeUpgrade` is `onlyRole(MANAGER_ROLE) {}` with an empty body -- no status gate, unlike `BalancerOracle._authorizeUpgrade` which reverts while `_getStatus()`. `initialize(address,address)` uses `initializer` with no reinitializer version, so a future implementation that adds an `initialize` can be re-initialized. Both are admin-role surfaces.
description: Chainlink oracle upgrade lacks the validity gate Balancer oracle enforces, and init has no version guard; confirm manager role is a timelock/multisig and no v2 initializer is planned.

LEAD | contract: CDPVault | function: liquidatePositionBadDebt | bug_class: permissionless-full-collateral-seizure | group_key: CDPVault | liquidatePositionBadDebt | permissionless-full-collateral-seizure
code_smells: `liquidatePositionBadDebt(owner, repayAmount)` is permissionless and sets `takeCollateral = position.collateral` (entire collateral) while the caller repays only `discountedPrice * collateral`. It is intended for underwater positions, but confirm the `CDPVault__noBadDebt` / unsafe-versus-badDebt branch cannot be reached while equity is still positive.
description: Anyone can seize all collateral of a position classified bad-debt for a discounted repayment; verify the bad-debt predicate is strictly below full collateral value.

## agent-03 (economic-security)

FINDING | contract: PoolV3 | function: _convertToShares/_convertToAssets | bug_class: broken-share-price-accounting | group_key: PoolV3 | _convertToShares | broken-share-price-accounting
path: LP -> deposit/redeem -> shares computed 1:1 with assets, ignoring totalAssets/totalSupply -> accrued interest never raises share value -> LPs of different epochs buy/sell shares at wrong price and one group is diluted
proof: `function _convertToShares(uint256 assets) internal pure returns (uint256 shares) { return assets; }` and `_convertToAssets(uint256 shares) ... { return shares; }` (lines 474-484) ignore `totalSupply()` and `totalAssets()`. `totalAssets()` returns `expectedLiquidity()` (line 224-226), which grows via `_calcBaseInterestAccrued` and `_calcQuotaRevenueAccrued` (line 210). Example: with 1000 underlying and 1000 supply and 100 underlying of accrued interest, `totalAssets()`=1100. A new LP calls `deposit(100)`: `shares = _convertToShares(1100->...)` returns `100` (line 244), not `100*1000/1100~90`. The new LP receives 100 shares, diluting the old 1000-share holder. Conversely an old LP calls `redeem(1000)`: assets=1000 (line 361) not 1100, so the old LP forfeits accrued interest. Every deposit and redeem prices shares at 1:1 and ignores the growing `totalAssets/totalSupply` ratio.
description: The pool mints and burns shares one-to-one with assets, so accrued interest never changes a share's value.
fix: Compute shares with `assets.mulDiv(totalSupply(), totalAssets(), rounding)` instead of returning the raw amount.

FINDING | contract: PoolV3 | function: updateQuotaRevenue | bug_class: wrong-access-control | group_key: PoolV3 | updateQuotaRevenue | wrong-access-control
path: any registered credit manager -> updateQuotaRevenue(int256 delta) -> `_setQuotaRevenue(current + delta)` -> credit manager sets arbitrary pool quota revenue -> LP yield accounting corrupted / steal yield
proof: `function updateQuotaRevenue(int256 quotaRevenueDelta) external override nonReentrant creditManagerOnly { _setQuotaRevenue((quotaRevenue().toInt256() + quotaRevenueDelta).toUint256()); }` (lines 736-746). The intended modifier `poolQuotaKeeperOnly` is commented out on line 742 and replaced with `creditManagerOnly`. `_setQuotaRevenue` adds accrued revenue then writes the new value (lines 771-778). In the correct Gearbox design only the PoolQuotaKeeper (which runs `updateRates` and passes `setQuotaRevenue`) may change this number. Here any credit manager (CDPVault is a credit manager) can pass any positive or negative `int256`. A malicious or buggy credit manager calls `updateQuotaRevenue(type(int256).max)` to inflate `expectedLiquidity`/LP yield, or a large negative delta to shrink it. `CDPVault` itself calls it with computed deltas (line 1529, 1645), but the guard permits arbitrary magnitudes.
description: Any credit manager sets the pool's quota revenue to any value because the caller guard is the wrong modifier.
fix: Restore the `poolQuotaKeeperOnly` guard on `updateQuotaRevenue` and keep `creditManagerOnly` off it.

FINDING | contract: PositionActionPendle | function: _onDecreaseLever | bug_class: uninitialized-return-underflow | group_key: PositionActionPendle | _onDecreaseLever | uninitialized-return-underflow
path: user -> decreaseLever EXACT_IN -> onCreditFlashLoan -> `_onDecreaseLever` returns 0 when `auxAction.args` empty -> `withdrawnCollateral=0` -> swap of 0 or residual `swapAmountOut - subDebt` underflow -> revert/DoS or fund loss
proof: In `_onDecreaseLever` (lines 2584-2598): `_onWithdraw(...)` withdraws collateral but its return value is discarded; `tokenOut` is only assigned inside `if (leverParams.auxAction.args.length != 0)` (line 2590-2597). When `auxAction.args` is empty, `tokenOut` stays `0`. In `onCreditFlashLoan` EXACT_IN path (lines 3170-3179): `leverParams.primarySwap.amount = withdrawnCollateral;` (now 0) then swap, `uint256 residualAmount = swapAmountOut - subDebt;` underflows when `subDebt>0` and swap out is 0/small. The withdrawn collateral sits in the proxy and is never swapped back to repay the credit flash loan; the `underlyingToken.transferFrom(receiver,pool,total)` in Flashlender (line 2280) then needs funds the proxy does not hold.
description: The decrease-lever hook returns zero when no aux action exists, so the repay swap uses a zero collateral amount.
fix: Assign `tokenOut` from the `_onWithdraw` return value on the no-aux-action branch.

FINDING | contract: PositionAction | function: decreaseLever | bug_class: missing-amount-bound | group_key: PositionAction | decreaseLever | missing-amount-bound
path: caller -> decreaseLever EXACT_IN -> `primarySwap.amount` is attacker-chosen and not capped to position debt -> `subDebt` can exceed debt -> credit flash loan of arbitrary size -> over-borrow/underflow at `-toInt256(subDebt)`
proof: In `decreaseLever` (lines 3056-3084) the EXACT_OUT branch caps `primarySwap.amount` to `min(totalDebt, amount)` (lines 3066-3068). The EXACT_IN branch has no such cap. `onCreditFlashLoan` sets `uint256 subDebt = leverParams.primarySwap.amount;` (line 3156) and calls `modifyCollateralAndDebt(..., -toInt256(subDebt))` (lines 3159-3165). `modifyCollateralAndDebt` clamps `debtToDecrease` to `maxRepayment` only inside `calcDebt` (lines 1471-1475), but `subDebt+fee` is approved and the flash loan principal `amount` is what Flashlender lends (`pool.lendCreditAccount(amount,...)`), so a large EXACT_IN amount borrows more credit than the position debt before the clamp, and the residual math at line 3179 `swapAmountOut - subDebt` underflows.
description: An exact-in decrease-lever borrows an uncapped credit amount that exceeds the position debt.
fix: Cap `primarySwap.amount` to `ICDPVault(vault).virtualDebt(position)` in the EXACT_IN branch too.

LEAD | contract: SwapAction | function: swap | bug_class: missing-slippage-limit | group_key: SwapAction | swap | missing-slippage-limit
code_smells: `pendleJoin` passes `swapParams.limit` as `minOut` but `getSwapToken` only supports BALANCER/UNIV3 (reverts otherwise); `kyberSwap` decodes the router result as a single `uint256` (line 4298) while the Kyber MetaAggregationRouter returns `(uint256 returnAmount, uint256 gasUsed)` for some routes, so `retAmount` may decode the wrong field. EXACT_OUT remainder uses `swapParams.limit - retAmount`, which underflows if the router returns more than `limit`.
description: Kyber return decoding and EXACT_OUT remainder subtraction may be wrong; the exact router ABI and revert path remain unverified.

LEAD | contract: SwapAction | function: pendleJoin | bug_class: balance-drain-of-all-tokens | group_key: SwapAction | pendleJoin | balance-drain-of-all-tokens
code_smells: `input.netTokenIn = IERC20(input.tokenIn).balanceOf(address(this));` (line 4365) overrides the caller-supplied amount with the proxy's entire balance of `tokenIn`, and approves it all to the Pendle router.
description: pendleJoin swaps the proxy's full tokenIn balance and ignores the requested amount; whether a caller can sweep residual proxy funds depends on the delegatecall flow, which remains unverified.

LEAD | contract: CDPVault | function: modifyCollateralAndDebt | bug_class: raw-spot-price-liquidation | group_key: CDPVault | modifyCollateralAndDebt | raw-spot-price-liquidation
code_smells: `spotPrice()` is read directly for collateral check (line 1519-1520) and liquidation (line 1594); `_isCollateralized` compares against `wmul(position.collateral, spotPrice_)`. No TWAP or staleness guard is applied here. The oracle implementations (ChainlinkOracle, BalancerOracle) determine whether the price is manipulable.
description: Vault safety and liquidation use a single spot price with no local smoothing; whether that price is manipulable depends on the configured oracle, which remains unverified.

LEAD | contract: BalancerOracle | function: update | bug_class: unsafe-price-update-condition | group_key: BalancerOracle | update | unsafe-price-update-condition
code_smells: The safe-price path stores `safePrice = currentPrice` under a condition on the price change and elapsed time; a large manipulation inside the acceptance window can be recorded as the safe price and later consumed by the CDPVault.
description: The Balancer oracle safe-price update window may accept a manipulated price; the exact threshold and caller timing remain unverified.

LEAD | contract: StakingLPEth | function: cooldownAssets/cooldownShares | bug_class: cooldown-overwrite | group_key: StakingLPEth | cooldownAssets | cooldown-overwrite
code_smells: `cooldowns[msg.sender].cooldownEnd = uint104(block.timestamp) + cooldownDuration;` and `underlyingAmount +=` (lines 1968-1969, 1981-1982). A second call resets `cooldownEnd` to now+duration while accumulating `underlyingAmount`, so a partial top-up delays the entire previously-cooled balance.
description: A new cooldown call restarts the timer for the whole accumulated amount; whether this griefs a user into a forced longer lock depends on call patterns and remains unverified.

LEAD | contract: RewardManager | function: _updateRewardIndex | bug_class: reward-index-on-vault-balance | group_key: RewardManager | _updateRewardIndex | reward-index-on-vault-balance
code_smells: `uint256 accrued = IERC20(tokens[i]).balanceOf(vault) - lastBalance;` (line 6183) treats the vault's entire reward-token balance as newly accrued rewards. Any direct transfer of a reward token to the vault (donation, or a token that is also collateral) inflates `accrued` and the share index.
description: Reward accrual uses the vault's raw token balance delta, so a donation skews the index; whether a reward token can also be swept as collateral remains unverified.

LEAD | contract: Flashlender | function: flashLoan | bug_class: fee-rounding-free-loan | group_key: Flashlender | flashLoan | fee-rounding-free-loan
code_smells: `uint256 fee = wmul(amount, protocolFee);` (line 2240) rounds down; for very small `amount` and a low `protocolFee`, `fee` can be 0, giving a free flash loan. `pool.repayCreditAccount(total - fee, 0, 0)` and `pool.mintProfit(fee)` then record zero profit.
description: Small flash loans may pay zero fee because the fee multiplication rounds down; the economic impact depends on the configured protocolFee and remains unverified.

LEAD | contract: PositionActionPendle | function: _onIncreaseLever | bug_class: whole-balance-collateral | group_key: PositionActionPendle | _onIncreaseLever | whole-balance-collateral
code_smells: `addCollateralAmount = ICDPVault(leverParams.vault).token().balanceOf(address(this));` (line 2574) takes the proxy's entire collateral-token balance as the amount to add, not the swap output. Residual tokens left on the proxy from prior actions get folded into the new position.
description: Increase-lever deposits the proxy's full collateral balance instead of the computed swap output; whether stray balances can be captured across calls remains unverified.

LEAD | contract: PositionAction | function: _borrow | bug_class: zero-approve-self-transfer | group_key: PositionAction | _borrow | zero-approve-self-transfer
code_smells: `underlyingToken.forceApprove(address(this), creditParams.amount); underlyingToken.safeTransferFrom(address(this), creditParams.creditor, creditParams.amount);` (lines 3296-3297) approves and transfers from the proxy to itself-sourced creditor. If `creditParams.amount` exceeds the actual borrowed amount received, the transfer reverts or drains pre-existing proxy balance.
description: Borrow transfers a caller-specified amount rather than the amount actually received from the vault; whether a mismatch can drain proxy dust remains unverified.
