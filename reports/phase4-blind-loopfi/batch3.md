# Batch 3 — agents 07-09 (first-principles, asymmetry, boundary)

## agent-07 (first-principles)

FINDING | contract: BalancerOracle | function: update | bug_class: oracle-liveness-latched-zero | group_key: BalancerOracle | update | oracle-liveness-latched-zero
path: update() -> `safePrice = currentPrice` written BEFORE recomputing currentPrice from pool invariant -> transient zero currentPrice latches safePrice=0 -> _getStatus() false forever -> all CDPVault spotPrice() consumers revert -> borrow/liquidate frozen; upgrade also blocked while _getStatus() true (circular)
proof: `safePrice = safePrice_ = currentPrice;` executes before currentPrice is recomputed from the pool invariant (L5273-5277, 5294, 5309-5322). `_getStatus()` returns `safePrice != 0 && block.timestamp - lastUpdate < stalePeriod`. If currentPrice is 0 at update time (totalSupply==0 / invariant==0 / rounding to 0 in wdiv(wmul(totalPi,invariant),totalSupply)), safePrice latches to 0, lastUpdate bumps, getStatus()==false. Recovery requires a later update() whose `safePrice=currentPrice` line runs with currentPrice already non-zero, but update() reverts inside updateWaitWindow and _authorizeUpgrade is blocked while _getStatus() is true (L5269-5271 circularity).
description: update() stores the price as the liveness source-of-truth before recomputing it, so a zero reading permanently bricks the oracle.
fix: Validate currentPrice > 0 before assigning safePrice, and decouple liveness gating from the price value.

LEAD | contract: CDPVault | function: liquidatePositionBadDebt | bug_class: bad-debt-liquidation-disincentive | group_key: CDPVault | liquidatePositionBadDebt | bad-debt-liquidation-disincentive
code_smells: takeCollateral=position.collateral, repayAmount=wmul(takeCollateral,discountedPrice) (L1679); bad-debt precondition calcTotalDebt>collateral*discountedPrice (L1672) forces the liquidator to repay ~collateral value for collateral worth the same, near-zero margin; `if (takeCollateral < position.collateral) revert repayAmountNotEnough` (L1675) plus a subsequent overwrite of repayAmount (L1679) may grief honest liquidators at boundary rounding.
description: Bad-debt liquidation yields near-zero margin to the liquidator and may revert at rounding boundaries; risk of stranded underwater positions.

LEAD | contract: PoolQuotaKeeperV3 | function: updateRates/getPoolQuotaRevenue | bug_class: quota-revenue-on-total-borrowed | group_key: PoolQuotaKeeperV3 | poolQuotaRevenue | quota-revenue-on-total-borrowed
code_smells: quota revenue = creditManagerBorrowed(creditManagers[token]) * rate (L4952,5016,5044-5053) uses the vault's whole borrowed amount, not the portion of debt that purchased that token's quota; CDPVault per-position deltas use a different basis, so item-level reconciliation may drift.
description: Global quota revenue is computed from total vault borrowed while positions update quota revenue separately.

LEAD | contract: PoolV3 | function: _convertToShares/_convertToAssets | bug_class: share-price-identity | group_key: PoolV3 | _convertToShares | share-price-identity
code_smells: _convertToAssets(shares)=>shares and _convertToShares(assets)=>assets (L481-484); profit mints shares to treasury 1:1 (L594-608), so totalAssets growth from expectedLiquidity never raises per-share redemption value for non-treasury LPs.
description: Shares are 1:1 with underlying so interest accrues to treasury by dilution only; verify against the intended economic spec.

LEAD | contract: PositionAction | function: increaseLever/decreaseLever | bug_class: permission-toggle-no-finally | group_key: PositionAction | increaseLever | permission-toggle-no-finally
code_smells: modifyPermission(position,self,true) before flashLoan, false after (L3039-3046,3064-3083); atomic revert unwinds in the same tx, but confirm per-user proxy isolation so a proxy cannot retain stale permission across txs.
description: Permission toggling around the flashloan is atomic per tx; proxy-per-user isolation is unverified.

LEAD | contract: CDPVault | function: liquidatePosition | bug_class: repay-penalty-profit-reconciliation | group_key: CDPVault | liquidatePosition | repay-penalty-profit-reconciliation
code_smells: repayAmount-penalty to pool + penalty transfer + mintProfit(penalty) vs repayCreditAccount(debt-newDebt,profit,0); if profit+debt-newDebt+penalty != repayAmount under rounding, a wei-level surplus/deficit lands on LPs (L1618-1646).
description: Liquidation repay/penalty/profit split needs a wei-level reconciliation check.

## agent-08 (asymmetry)

FINDING | contract: Locking | function: initiateCooldown | bug_class: cooldown-state-overwrite | group_key: Locking | initiateCooldown | cooldown-state-overwrite
path: initiateCooldown(100) then initiateCooldown(10) -> second overwrites cooldownAmount=10 and cooldownStart=now -> first 100-token cooldown discarded, withdraw() pays only 10, remaining 90 stay locked
proof: initiateCooldown stores `cooldownStart = block.timestamp; cooldownAmount = _amount` (L2102-2103) with no accumulation; withdraw() pays cooldownAmount then resets to 0 (L2110,2121). Deposit side `deposits[].amount +=` accumulates but the withdraw side `cooldownAmount =` overwrites, with no partial-withdraw branch for the superseded amount.
description: A second initiateCooldown silently overwrites the first cooldown amount so the user can withdraw only the last amount.
fix: Accumulate cooldownAmount (or require the full balance) instead of overwriting.

FINDING | contract: CDPVault | function: liquidatePosition | bug_class: liquidation-branch-asymmetry | group_key: CDPVault | liquidatePosition | liquidation-branch-asymmetry
path: liquidator pays (repayAmount-penalty)+penalty = repayAmount to pool, but debt reduced only by deltaDebt=repayAmount*liquidationPenalty -> the (repayAmount-deltaDebt) gap is unaccounted liquidity with no debt reduction, unlike liquidatePositionBadDebt which repays full debtData.debt
proof: deltaDebt=repayAmount*liquidationPenalty (L1603); takeCollateral=repayAmount/discountedPrice. Example repayAmount=100, liquidationPenalty=0.9: deltaDebt=90, penalty=10, liquidator pays 90+10=100, pool receives 100, debt reduced only 90, and the 10 penalty is ALSO minted via mintProfit(penalty) (L1642). Cash-in (100) exceeds debt reduction (90) with the penalty both transferred and minted.
description: The liquidator pays the full repay amount while debt decreases by only repayAmount times the penalty, and the penalty is both transferred to the pool and minted to treasury.
fix: Make the amount transferred to the pool equal the debt actually repaid (deltaDebt); route the penalty once (transfer OR mint, not both).

FINDING | contract: CDPVault | function: liquidatePosition | bug_class: penalty-payment-double-transfer | group_key: CDPVault | liquidatePosition | penalty-payment-double-transfer
path: transfer (repayAmount-penalty) to pool (L1612) then transfer penalty to pool again (L1641) then mintProfit(penalty) (L1642) -> penalty is both paid in and minted, inflating pool liquidity without matching debt reduction
proof: See group_key recipient. The same root as liquidation-branch-asymmetry with the cash-in vs debt-reduction gap = repayAmount*(1-liquidationPenalty).
description: The penalty is transferred into the pool and minted to treasury, so liquidity is recorded with no matching debt decrement.
fix: Route the penalty once; do not both transfer and mint the same penalty.

LEAD | contract: CDPVault | function: withdraw | bug_class: payout-recipient-asymmetry | group_key: CDPVault | withdraw | payout-recipient-asymmetry
code_smells: deposit() and withdraw() both pass `owner: to, collateralizer: msg.sender`; withdraw decreases `to`'s collateral but transfers tokens to `collateralizer` (msg.sender) at L1513. A permitted agent calling withdraw on behalf of owner `to` receives the collateral itself.
description: A permitted operator who calls withdraw drains the owner's collateral to itself; confirm permission holders are trusted receivers.

LEAD | contract: Flashlender | function: flashLoan | bug_class: repayment-accounting-asymmetry | group_key: Flashlender | flashLoan | repayment-accounting-asymmetry
code_smells: flashLoan/creditFlashLoan transfer `total` (amount+fee) into pool but call repayCreditAccount(total-fee,0,0)+mintProfit(fee) (L2251,2280); the two-step split must net exactly to total into pool with amount debt reduction.
description: The transfer/repay/mint split in both flash paths needs an invariant check that the pool neither leaks nor double-counts the fee.

LEAD | contract: CDPVault | function: modifyCollateralAndDebt | bug_class: quota-revenue-sign-asymmetry | group_key: CDPVault | modifyCollateralAndDebt | quota-revenue-sign-asymmetry
code_smells: borrow branch uses quotaRevenueChange=_calcQuotaRevenueChange(deltaDebt) (requested delta); repay branch uses _calcQuotaRevenueChange(-int(debtData.debt-newDebt)) (principal change, excluding quota interest); the two sides update pool quota revenue on different bases.
description: Borrow and repay compute quota revenue change on different debt bases, so pool quota revenue can drift from true outstanding quota.

LEAD | contract: CDPVault | function: liquidatePosition | bug_class: missing-reward-payout-on-seizure | group_key: CDPVault | liquidatePosition | missing-reward-payout-on-seizure
code_smells: _modifyPosition reduces reward shares via deltaCollateral but liquidation never calls handleRewardsOnWithdraw to pay out/clear the liquidated user's accrued rewards (L1387-1391).
description: The liquidated user's accrued rewards are never paid out or cleared on seizure, leaving them stranded or mis-distributed.

LEAD | contract: PositionAction | function: onCreditFlashLoan | bug_class: debt-delta-asymmetry | group_key: PositionAction | onCreditFlashLoan | debt-delta-asymmetry
code_smells: EXACT_IN repays -subDebt then again -residualAmount (residual=swapAmountOut-subDebt); total debt repaid=swapAmountOut exceeds the flash amount subDebt+fee, and collateral withdrawn may not equal swapAmountOut worth; three different amount bases across the two deltas and the flash repayment.
description: decreaseLever's credit branch repays debt in two deltas derived from swap output rather than the flash amount, so debt and collateral deltas can diverge from the withdrawn collateral.

LEAD | contract: PositionAction4626 | function: _onDecreaseLever | bug_class: lever-collateral-unit-asymmetry | group_key: PositionAction4626 | _onDecreaseLever | lever-collateral-unit-asymmetry
code_smells: _onDecreaseLever redeems ERC4626 shares (withdrawnCollateral as shares); _onIncreaseLever computes addCollateralAmount in underlying and treats upFrontAmount as share in one branch (L3883) and underlying in another (L3886) depending on auxSwap presence.
description: Increase and decrease lever interpret upFront token units inconsistently between share and underlying branches; rounding/mis-accounting unverified.

LEAD | contract: StakingLPEth | function: cooldownAssets | bug_class: partial-cooldown-overwrite | group_key: StakingLPEth | cooldownAssets | partial-cooldown-overwrite
code_smells: cooldownAssets/cooldownShares `underlyingAmount += assets` (accumulate) but `cooldownEnd = block.timestamp + cooldownDuration` (overwrite); a second cooldown restarts the timer for already-matured assets.
description: Subsequent cooldown resets the deadline for previously matured amounts; impact is delay, needs design confirmation.

## agent-09 (boundary)

FINDING | contract: PositionAction | function: onFlashLoan/onCreditFlashLoan | bug_class: unvalidated-flashloan-initiator | group_key: PositionAction | onFlashLoan | unvalidated-flashloan-initiator
path: any EOA -> Flashlender.flashLoan(proxy, token, amount, maliciousData) -> Flashlender calls proxy.onFlashLoan(msg.sender=EOA, ...) -> callback ignores `initiator`, only checks msg.sender==flashlender -> decodes attacker `data` into LeverParams -> runs swapAction.swap + ICDPVault.modifyCollateralAndDebt against attacker-chosen position
proof: `onFlashLoan(address /*initiator*/, ...)` at L3092 and `onCreditFlashLoan` at L3144 ignore the initiator argument; the only gate is `msg.sender == address(flashlender)`. When invoked out-of-band the proxy lacks the in-flight modifyPermission so a random position reverts, BUT the attacker picks a position they control where they already granted the proxy permission, then forces the proxy to borrow/swap with attacker-controlled primarySwap (assetIn/recipient unchecked outside increaseLever) and residual transfers (L4144-4150) to attacker-chosen residualRecipient.
description: The flashloan callbacks trust the caller of the public flashlender and never verify that the initiator is the proxy itself, so a third party can drive the proxy's borrow/swap path with arbitrary calldata.
fix: Require `initiator == address(this)` in both callbacks, and reject callbacks whose decoded params do not match an in-flight request (store a commitment before flashLoan).

FINDING | contract: PositionAction | function: multisend | bug_class: unrestricted-delegatecall | group_key: PositionAction | multisend | unrestricted-delegatecall
path: proxy owner -> delegatecall multisend -> loops targets[i].call/delegatecall with no allowlist -> arbitrary code in proxy storage context, including attacker contracts via delegateCall
proof: `multisend` (L2980-2997) is guarded only by `onlyDelegatecall`; `delegateCall[i]` lets the caller delegatecall any target (including attacker contracts) into the proxy's storage context, so it can rewrite proxy storage or mutate the persistent approval surface.
description: multisend allows arbitrary external calls and delegatecalls from the proxy with no target or selector allowlist.
fix: Allowlist multisend targets to Action contracts, disallow delegatecall to non-allowlisted addresses, and ensure the proxy holds no residual allowances between transactions.

FINDING | contract: PositionAction | function: increaseLever/decreaseLever | bug_class: blanket-permission-during-callback | group_key: PositionAction | increaseLever | blanket-permission-during-callback
path: modifyPermission(position, self, true) set before flashLoan -> callback reentered by Flashlender with attacker-routable data -> permission live for attacker-supplied actions on this position -> clear after
proof: `IPermission(vault).modifyPermission(position, self, true)` at L3039/L3064 sets full permission before the flashloan and clears after (L3046/L3083). Within that window Flashlender reenters the callback; combined with the unvalidated initiator (FINDING-09-01) the permission is live for attacker-driven actions against this position.
description: Lever flows grant the proxy blanket permission on the position for the duration of the flashloan, amplifying the unvalidated-callback issue.
fix: Scope permission to the exact validated leverParams; reject callbacks that do not match an in-flight commitment.

LEAD | contract: StakingLPEth | function: cooldownAssets/cooldownShares | bug_class: cooldown-restart | group_key: StakingLPEth | cooldownAssets | cooldown-restart
code_smells: Both set `cooldowns[msg.sender].cooldownEnd = uint104(block.timestamp) + cooldownDuration` AND `+= assets` (L1963-1985); a second cooldown restarts the entire timer for tokens already queued.
description: A new cooldown call restarts the whole cooldown timer; whether per-amount cooldowns are intended is unverified.

LEAD | contract: Locking | function: withdraw | bug_class: cooldown-bypass | group_key: Locking | withdraw | cooldown-bypass
code_smells: When `cooldownPeriod == 0` the `else` branch withdraws the entire `deposits.amount` (L2110-2126), bypassing a previously initiated cooldown if the owner lowers the period to 0.
description: Owner setting the cooldown period to zero makes already-locked balances instantly withdrawable.

LEAD | contract: CDPVault | function: withdraw | bug_class: naming-vs-behavior-mismatch | group_key: CDPVault | withdraw | naming-vs-behavior-mismatch
code_smells: `withdraw(to, amount)` uses `owner: to` so the permission for decreasing collateral is checked against `to` and the receiver is also `to` (L1239-1265); callers cannot withdraw to a third party on behalf of an owner.
description: The withdraw naming suggests third-party receiver but owner==receiver; behavior is safe, flag for documentation.

LEAD | contract: PositionAction4626 | function: _onWithdraw | bug_class: untrusted-4626-collateral | group_key: PositionAction4626 | _onWithdraw | untrusted-4626-collateral
code_smells: The hook trusts `IERC4626(collateral).asset()` and `redeem()` return amounts (L3850-3923); if the registered vault's collateral is a malicious/rebasing ERC4626, redeem output may not match expectation. Registry does not validate that collateral is a genuine ERC4626 for the 4626 impl.
description: The 4626 hook trusts the collateral's redeem semantics; deployment wiring must guarantee only genuine ERC4626 collateral is used.

LEAD | contract: VaultRegistry | function: removeVault/getUserTotalDebt | bug_class: aggregate-drops-removed-vault | group_key: VaultRegistry | getUserTotalDebt | aggregate-drops-removed-vault
code_smells: `getUserTotalDebt` iterates `vaultList` (L2340-2384); removing a vault with live positions silently excludes its debt from the aggregate.
description: Vault removal drops debt from the user aggregate; whether any consumer uses it for risk decisions is unverified.

LEAD | contract: ChainlinkOracle | function: _fetchAndValidate | bug_class: missing-round-check | group_key: ChainlinkOracle | _fetchAndValidate | missing-round-check
code_smells: Staleness uses `block.timestamp - updatedAt <= stalePeriod` but does not check `answeredInRound >= roundId`, and only validates `answer > 0` with no min/max sanity bound (L5434-5448).
description: A carried-forward round can pass the staleness check while being stale-equivalent; no price bounds are enforced.

LEAD | contract: Silo | function: withdraw | bug_class: receiver-trust-boundary | group_key: Silo | withdraw | receiver-trust-boundary
code_smells: `silo.withdraw(to, amount)` and `StakingLPEth.unstake(receiver)` let a user direct withdrawals to any address; cooldowns are keyed by msg.sender so no cross-user theft (L991, L1947).
description: Withdrawals can be sent to arbitrary receivers but remain keyed to the caller; boundary is sound, noted for completeness.
