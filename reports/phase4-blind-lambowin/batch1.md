# Blind A — code4rena_lambowin_2025_02 — RAW agent outputs

Repo: code-423n4/2024-12-lambowin @ 4eff430da9c1e040b55fa499c4b78b252ecc7c41
Bundle: bundle/ (scope.txt + src/, copied read-only from repo/ at the pinned commit)
Agents: 12 hacking-agents, toolsets=['file'] only, 4 batches x 3.

## Batch 1 (access-control, execution-trace, math-precision)

### access-control
FINDING | contract: VirtualToken | function: cashIn | bug_class: incorrect-mint-amount | group_key: VirtualToken | cashIn | incorrect-mint-amount
guard_gap: cashOut burns the same `amount` it pays out, but cashIn mints `msg.value` and never ties the mint to `amount`.
path: caller → cashIn(amount) with msg.value != amount → _mint(msg.sender, msg.value)
proof: ERC20 branch pulls `amount` tokens then mints `msg.value` (0 on non-native) — attacker gets either nothing or free units.
description: cashIn mints msg.value but only the native path requires it equals amount, so a caller on a non-native token mints far more than the tokens paid.
fix: Mint `amount` instead of `msg.value` in cashIn, so the mint matches the asset the caller pays.

FINDING | contract: VirtualToken | function: cashIn | bug_class: native-branch-mint-mismatch | group_key: VirtualToken | cashIn | native-branch-mint-mismatch
guard_gap: `_transferAssetFromUser` checks `msg.value >= amount` while cashIn mints `msg.value`.
path: caller → cashIn(amount) → transfer guard and mint read different values
proof: non-native branch: msg.value=0, amount=X → pulls X, mints 0. Guard and mint do not share a value.
description: The transfer guard and the mint read different values, so a caller can pay the underlying amount and mint msg.value units, or pay and mint zero.
fix: Use one local `amount` for both the transfer and the mint, and check `msg.value` equals zero on the ERC20 branch.

FINDING | contract: LamboToken | function: initialize | bug_class: unprotected-initializer | group_key: LamboToken | initialize | unprotected-initializer
guard_gap: initialize has no access control and no factory-only guard.
path: attacker → Clones.clone(impl) (public) → initialize("X","X") → _mint(msg.sender, TOTAL_AMOUNT_OF_QUOTE_TOKEN)
proof: initialize requires only `_totalSupply == 0`; direct clone + initialize mints 1e8*1e18 to attacker.
description: Any caller can initialize the LamboToken implementation or any clone and mint the whole supply to themselves before the factory does.
fix: Guard initialize with onlyFactory or store the factory address and require msg.sender equals it.

FINDING | contract: LamboRebalanceOnUniwap | function: initialize | bug_class: unprotected-initializer | group_key: LamboRebalanceOnUniwap | initialize | unprotected-initializer
guard_gap: public `initializer` with no deploy-time lock; UUPS `_authorizeUpgrade` is onlyOwner.
path: attacker → initialize(attacker, vETH, pool, 0) on fresh proxy → __Ownable_init(attacker) → upgradeToAndCall(malicious)
proof: initialize takes `_multiSign` as owner with no `require(msg.sender == deployer)`.
description: Any caller can front-run the proxy initialize and become owner, then upgrade the implementation to a malicious one.
fix: Initialize in the same transaction as deployment, or restrict initialize to the deployer.

LEAD | contract: LamboFactory | function: createLaunchPad | bug_class: unvalidated-loan-amount | group_key: LamboFactory | createLaunchPad | unvalidated-loan-amount
code_smells: virtualLiquidityAmount is caller-supplied and passed straight to takeLoan with no min/cap check.
description: The caller sets the loan amount freely, so the debt minted to the new pool tracks an arbitrary value; we did not confirm how the debt is later repaid.

LEAD | contract: LamboFactory | function: createLaunchPad | bug_class: missing-whiteList-on-quote | group_key: LamboFactory | createLaunchPad | missing-whiteList-on-quote
code_smells: LamboFactory.whiteList gates virtualLiquidityToken, but LamboVEthRouter.createLaunchPadAndInitialBuy only checks VirtualToken(vETH).isValidFactory(lamboFactory).
description: The router calls the factory without confirming the vToken is whitelisted there; whether a factory with vETH not whitelisted lets the launch revert is unverified.

LEAD | contract: LamboVEthRouter | function: _buyQuote | bug_class: unverified-partner-pool | group_key: LamboVEthRouter | _buyQuote | unverified-partner-pool
code_smells: _buyQuote calls pairFor(factory, vETH, quoteToken).swap(...) with no check the pair exists or holds reserves.
description: The swap trusts a computed pair address; probably safe because the factory creates the pair, but init-code-hash match unconfirmed.

LEAD | contract: LamboVEthRouter | function: _sellQuote | bug_class: fee-transfer-to-owner | group_key: LamboVEthRouter | _sellQuote | fee-transfer-to-owner
code_smells: _sellQuote sends `fee` to payable(owner()) with no fallback; a non-receiving owner makes every sell revert.
description: The fee path depends on the owner accepting ETH, so a non-receiving owner blocks every sell; the minReturn is checked after cashOut.

LEAD | contract: LamboVEthRouter | function: _buyQuote | bug_class: native-refund-rounding | group_key: LamboVEthRouter | _buyQuote | native-refund-rounding
code_smells: refund uses `msg.value - amountXIn - fee - 1`, leaving up to 1 wei per buy; no sweep function.
description: Each buy leaves 1 wei in the router, and the router has no function to extract it; we did not confirm a drain path.

LEAD | contract: VirtualToken | function: takeLoan | bug_class: per-block-cap-sybil | group_key: VirtualToken | takeLoan | per-block-cap-sybil
code_smells: MAX_LOAN_PER_BLOCK caps total loans per block across all factories.
description: The per-block loan cap is shared, so a caller can launch pools first and consume the cap; we did not confirm the exact gas ordering.

LEAD | contract: LamboRebalanceOnUniwap | function: rebalance | bug_class: unguarded-rebalance-params | group_key: LamboRebalanceOnUniwap | rebalance | unguarded-rebalance-params
code_smells: rebalance(directionMask, amountIn, amountOut) callable by anyone (nonReentrant only).
description: Any caller chooses the borrow amount and swap direction, and amountOut is decoded but never checked; profit-negative rejection unconfirmed.

LEAD | contract: LamboRebalanceOnUniwap | function: _executeBuy | bug_class: unvalidated-swap-output | group_key: LamboRebalanceOnUniwap | _executeBuy | unvalidated-swap-output
code_smells: _executeBuy uses a fixed `0` minimum output and ignores amountOut.
description: The buy path takes a zero minimum output and ignores the caller's amountOut, so a manipulated pool gets a poor swap; whether this loses flash-loan principal is unverified.

LEAD | contract: LamboToken | function: initialize | bug_class: name-collision | group_key: LamboToken | initialize | name-collision
code_smells: initialize sets __name/__symbol with no uniqueness or length check.
description: The token name and symbol are freely chosen with no dedup, so a clone can impersonate another token; this is a market risk not a fund bug.

LEAD | contract: LamboFactory | function: addVTokenWhiteList | bug_class: missing-zero-address-check | group_key: LamboFactory | addVTokenWhiteList | missing-zero-address-check
code_smells: addVTokenWhiteList / removeVTokenWhiteList accept address(0).
description: The whitelist setter takes any address including zero; whether removing a live vToken strands existing pools' debt is unverified.

LEAD | contract: LamboVEthRouter | function: updateFeeRate | bug_class: fee-rate-without-bound | group_key: LamboVEthRouter | updateFeeRate | fee-rate-without-bound
code_smells: updateFeeRate allows any value up to feeDenominator (100%).
description: The owner can set the fee to 100% instantly, so a user selling gets nothing; this is an owner-rug path driven by the fee setter.

LEAD | contract: LamboRebalanceOnUniwap | function: extractProfit | bug_class: owner-drain | group_key: LamboRebalanceOnUniwap | extractProfit | owner-drain
code_smells: extractProfit(to, token) sends the whole token balance to any `to` the owner chooses.
description: The owner can sweep any token balance to any address; whether any balance is user-owned during normal operation is unverified.

LEAD | contract: VirtualToken | function: repayLoan | bug_class: unused-repay-path | group_key: VirtualToken | repayLoan | unused-repay-path
code_smells: repayLoan is onlyValidFactory; a valid factory can burn any holder's balance to reduce debt of `to` without approval.
description: A valid factory can burn any address's balance through repayLoan without consent; whether the debt accounting lets it target other holders is unverified.
TOTAL: 4 findings, 12 leads

### execution-trace
FINDING | contract: LamboFactory | function: createLaunchPad | bug_class: pool-mint-recipient-ignored | group_key: LamboFactory | createLaunchPad | pool-mint-recipient-ignored
path: LaunchPadUtils.TOTAL_AMOUNT_OF_QUOTE_TOKEN → safeTransfer(quoteToken, pool) → IPool(pool).mint(address(this)) → mint reverts
proof: LamboToken mints 1e26 to the factory; createLaunchPad sends 1e26 to pool (line 395); UniswapV2Pair.mint computes liquidity from balanceOf(this)-reserve and reverts on 0.
description: LamboFactory sends the full quote to the pool, so IPool.mint sees zero pair balance and reverts. createLaunchPad fails for every caller.
fix: Mint from the pool's own balance or pass the correct minimum-liquidity recipient.

FINDING | contract: LamboVEthRouter | function: _buyQuote | bug_class: excess-eth-stuck | group_key: LamboVEthRouter | _buyQuote | excess-eth-stuck
path: buyQuote payable → _buyQuote refund only when msg.value > amountXIn + fee + 1 → exactly-one-wei gap stays stuck
proof: msg.value = amountXIn + fee + 1 exactly → condition false → 1 wei stays. Router has no ETH sweep.
description: The refund branch skips when msg.value equals amountXIn plus fee plus one, so that wei stays in the router forever. No function sends it out.
fix: Refund msg.value - amountXIn - fee unconditionally, or add an owner sweep for stray ETH.

FINDING | contract: LamboVEthRouter | function: createLaunchPadAndInitialBuy | bug_class: missing-slippage | group_key: LamboVEthRouter | createLaunchPadAndInitialBuy | missing-slippage
path: createLaunchPadAndInitialBuy(...) → _buyQuote(quoteToken, buyAmount, 0) → minReturn hardcoded 0 → sandwich the new pool
proof: _buyQuote with minReturn 0 means require(amountYOut >= 0) always passes; no minReturn parameter exists.
description: createLaunchPadAndInitialBuy calls _buyQuote with minReturn zero, so the first buyer accepts any output from the new pool.
fix: Add a minReturn parameter to createLaunchPadAndInitialBuy and forward it to _buyQuote.

FINDING | contract: LamboVEthRouter | function: createLaunchPadAndInitialBuy | bug_class: stale-allowance-takeover | group_key: LamboVEthRouter | _buyQuote | stale-allowance-takeover
path: user approves quoteToken to router → router spends only per-call → allowance above one call's amount stays live
proof: _buyQuote and _sellQuote never reduce allowance to zero on partial usage.
description: Users must approve the router for quoteToken, and the router spends only per-call, so any approval above one call's amount stays live.
fix: Use per-call exact approvals or permit, and document that users must reset the allowance after selling.

LEAD | contract: LamboVEthRouter | function: sellQuote | bug_class: no-pool-revert | group_key: LamboVEthRouter | sellQuote | no-pool-revert
code_smells: sellQuote / getSellQuote call pairFor + getReserves without checking the pair exists; getReserves reverts on empty.
description: A seller against a pool with zero reserves reverts the whole call after transferFrom. We did not confirm a pool state that lets an attacker profit.

LEAD | contract: VirtualToken | function: cashIn | bug_class: mint-msgvalue-mismatch | group_key: VirtualToken | cashIn | mint-msgvalue-mismatch
code_smells: cashIn mints msg.value; ERC20 branch transfers amount and never checks msg.value.
description: For a non-native underlying, cashIn pulls amount tokens but mints msg.value vETH. We did not find a caller that sets the two amounts apart.

LEAD | contract: VirtualToken | function: cashOut | bug_class: reentrancy-callback | group_key: VirtualToken | cashOut | reentrancy-callback
code_smells: cashOut burns then calls msg.sender with ETH without a reentrancy guard.
description: The burn happens before the external ETH send; a whitelisted contract caller can re-enter during that send.

LEAD | contract: VirtualToken | function: takeLoan | bug_class: never-repaid-debt | group_key: VirtualToken | takeLoan | never-repaid-debt
code_smells: takeLoan mints to `to` and raises _debt[to]; no in-scope path calls repayLoan.
description: The factory mints virtual liquidity to the pool and records permanent debt; no in-scope path removes it.

LEAD | contract: VirtualToken | function: takeLoan | bug_class: per-block-limit-bypass | group_key: VirtualToken | takeLoan | per-block-limit-bypass
code_smells: MAX_LOAN_PER_BLOCK resets when block.number > lastLoanBlock.
description: A valid factory can mint up to 300 ether of vETH for a new pool each block; attacker profit without owning a factory unconfirmed.

LEAD | contract: LamboRebalanceOnUniwap | function: onMorphoFlashLoan | bug_class: arbitrary-amountin-flashloan | group_key: LamboRebalanceOnUniwap | onMorphoFlashLoan | arbitrary-amountin-flashloan
code_smells: rebalance accepts any amountIn/amountOut; amountOut never used; _executeBuy passes 0 min out.
description: Any caller starts a flash loan of any size and forces buy or sell with no minimum output.

LEAD | contract: LamboRebalanceOnUniwap | function: rebalance | bug_class: profit-measured-not-forwarded | group_key: LamboRebalanceOnUniwap | rebalance | profit-measured-not-forwarded
code_smells: rebalance requires profit>0 but never transfers profit or repays loan from it.
description: Profit stays as WETH for onlyOwner extractProfit. We did not find a way to take the profit.

LEAD | contract: LamboRebalanceOnUniwap | function: _executeBuy | bug_class: direction-mask-parse | group_key: LamboRebalanceOnUniwap | onMorphoFlashLoan | direction-mask-parse
code_smells: _v3pool = uint256(uint160(uniswapPool)) | directionMask; branch compares exact == _BUY_MASK.
description: Any other mask value runs the sell path and ORs low bits into the pool address. We did not confirm the low bits change the swap target.

LEAD | contract: LamboFactory | function: createLaunchPad | bug_class: virtual-amount-unused | group_key: LamboFactory | createLaunchPad | virtual-amount-unused
code_smells: createLaunchPad passes virtualLiquidityAmount to takeLoan and emits it but never checks the pair received it.
description: The factory forwards virtualLiquidityAmount to takeLoan with no check that the amount matches the pool loan.

LEAD | contract: LamboFactory | function: _deployLamboToken | bug_class: clone-predictable | group_key: LamboFactory | _deployLamboToken | clone-predictable
code_smells: Clones.clone with a salt from a global counter → predictable quoteToken address.
description: The clone address is known before the transaction lands; front-run pool setup unconfirmed.

LEAD | contract: LamboToken | function: initialize | bug_class: owner-not-set | group_key: LamboToken | initialize | owner-not-set
code_smells: initialize sets _transferOwnership(address(0)); only _totalSupply == 0 guards.
description: Each clone is initialized with no owner; a second initialize reverts on supply. We did not find a path to re-init.

LEAD | contract: LamboVEthRouter | function: _buyQuote | bug_class: cashin-native-branch | group_key: LamboVEthRouter | _buyQuote | cashin-native-branch
code_smells: _buyQuote calls cashIn{value: amountXIn}(amountXIn) after fee subtraction then transfers to the pair.
description: The cashIn mints vETH to the router then sends it to the pair; order and amounts match. We did not confirm a stale-reserve path.

LEAD | contract: LamboVEthRouter | function: _sellQuote | bug_class: cashout-mints-eth-unsent | group_key: LamboVEthRouter | _sellQuote | cashout-mints-eth-unsent
code_smells: _sellQuote calls cashOut(amountXOut) then pays amountXOut-fee, fee to owner separately.
description: cashOut sends amountXOut and the router forwards amountXOut plus fee; balances. We did not confirm a revert-leftover path.

LEAD | contract: LamboVEthRouter | function: updateFeeRate | bug_class: fee-unsynchronized | group_key: LamboVEthRouter | updateFeeRate | fee-unsynchronized
code_smells: updateFeeRate sets feeRate up to 10000; buy and sell apply it on different sides.
description: The owner sets feeRate up to the denominator, which removes all output. We did not confirm a user loss beyond the owner fee.

LEAD | contract: LamboVEthRouter | function: _buyQuote | bug_class: reserve-read-before-cashin | group_key: LamboVEthRouter | _buyQuote | reserve-read-before-cashin
code_smells: _buyQuote reads getReserves before cashIn and the transfer to the pair.
description: The output is computed from reserves before the router adds vETH. We did not confirm a mispricing.

LEAD | contract: LamboRebalanceOnUniwap | function: extractProfit | bug_class: arbitrary-token-sweep | group_key: LamboRebalanceOnUniwap | extractProfit | arbitrary-token-sweep
code_smells: extractProfit(to, token) sweeps any token to any address, onlyOwner.
description: The owner can move any token held by the contract to any address; user deposits in the contract unconfirmed.

LEAD | contract: LamboRebalanceOnUniwap | function: _executeSell | bug_class: cashin-msgvalue-ignored | group_key: LamboRebalanceOnUniwap | _executeSell | cashin-msgvalue-ignored
code_smells: _executeSell withdraws WETH then cashIn{value:amountIn}(amountIn) then swaps; output not measured.
description: The sell path swaps a fixed amountIn and never measures the WETH it gets back.
TOTAL: 3 findings, 18 leads

### math-precision
FINDING | contract: VirtualToken | function: _update | bug_class: debt-check-bypass | group_key: VirtualToken | _update | debt-check-bypass
path: borrower mints vETH → debt == balance → transfers surplus to another address → _update checks the sender only → recipient holds free vETH → cashOut
proof: The invariant "sender balance >= value+debt" only guards the sender, so a borrower with balance==debt moves any surplus above debt to another address; that vETH is redeemable at cashOut with no burn of debt.
description: The transfer check tests only the sender, so a borrower moves vETH with debt attached to a different address that then redeems it.
fix: Track debt on the token itself and burn debt on transfer, or block transfers when the sender holds any debt.

FINDING | contract: VirtualToken | function: cashIn | bug_class: mint-uses-msg-value | group_key: VirtualToken | cashIn | mint-uses-msg-value
path: router calls cashIn(amount) for ERC20 underlying → _transferAssetFromUser pulls amount → _mint(msg.sender, msg.value) mints 0
proof: underlying = USDC. cashIn(1e9) with msg.value=0 pulls 1e9 USDC then mints 0. cashOut burns `amount`.
description: cashIn mints msg.value and not amount, so an ERC20 deposit mints zero vETH while the tokens leave the caller.
fix: Mint `amount` in cashIn and use msg.value only to validate native deposits.

FINDING | contract: LamboVEthRouter | function: getBuyQuote | bug_class: fee-rounding-mismatch | group_key: LamboVEthRouter | getBuyQuote | fee-rounding-mismatch
path: buyQuote → _buyQuote rounds fee DOWN via amountXIn*feeRate/10000
proof: amountXIn=99, feeRate=100 → fee = 0. Fee truncates to zero for any amountXIn < 100 regardless of feeRate.
description: The buy fee truncates to zero for trades below 100 wei, so small buyers pay no fee.
fix: Round the fee up in _buyQuote and getBuyQuote.

LEAD | contract: LamboVEthRouter | function: _buyQuote | bug_class: refund-dust-misaccount | group_key: LamboVEthRouter | _buyQuote | refund-dust-misaccount
code_smells: refund branch fires only when msg.value > amountXIn + fee + 1 and keeps 1 wei.
description: The refund guard keeps 1 wei and leaves surplus when msg.value sits between the net amount and the fee. We did not prove an extraction path.

FINDING | contract: LamboVEthRouter | function: _buyQuote | bug_class: unused-msg-value-stranded | group_key: LamboVEthRouter | _buyQuote | unused-msg-value-stranded
path: buyQuote with msg.value > amountXIn + fee + 1 → refund surplus minus 1 → 1 wei stays every call
proof: msg.value=5e18, feeRate=100, amountXIn=1e18 → refund 3.9999...e18, 1 wei stays.
description: The surplus refund branch subtracts the post-fee amountIn and leaves 1 wei stranded on every call.
fix: Compute refund as msg.value minus actual ETH spent with no forced off-by-one.

FINDING | contract: VirtualToken | function: takeLoan | bug_class: loan-limit-per-block-off | group_key: VirtualToken | takeLoan | loan-limit-per-block-off
path: validFactory takeLoan at block N → loanedAmountThisBlock reset only when block.number > lastLoanBlock
proof: MAX_LOAN_PER_BLOCK=300e18; one createLaunchPad with virtualLiquidityAmount=300 ether fills the whole per-block budget, every other launch same block reverts.
description: One launch that borrows 300 ether uses the whole per-block budget, so every other launch fails in that block.
fix: Cap the per-call borrow, or share a fair budget.

LEAD | contract: LamboRebalanceOnUniwap | function: rebalance | bug_class: profit-accounting-unchecked | group_key: LamboRebalanceOnUniwap | rebalance | profit-accounting-unchecked
code_smells: profit = balanceAfter - balanceBefore requires profit>0 but amountOut is never used; extractProfit later sweeps all.
description: The rebalance measures WETH profit as a raw balance delta and ignores amountOut. We did not confirm a non-owner attacker gains.

LEAD | contract: LamboRebalanceOnUniwap | function: _getTokenInOut | bug_class: odd-sum-half-rounding | group_key: LamboRebalanceOnUniwap | _getTokenInOut | odd-sum-half-rounding
code_smells: targetBalance = (wethBalance + vethBalance) / 2 truncates down; 1-wei skew reverts.
description: The half-sum target truncates, so a 1-wei imbalance reverts or picks the wrong direction. The exact losing case is unproven.

LEAD | contract: LamboFactory | function: createLaunchPad | bug_class: fixed-quote-supply-coupling | group_key: LamboFactory | createLaunchPad | fixed-quote-supply-coupling
code_smells: Every launch transfers fixed 1e26 into the pair; pair price set by virtualLiquidityAmount with no bounds.
description: The caller sets virtualLiquidityAmount with no bounds against a fixed 1e26 quote amount, so the caller chooses the pool start price.

LEAD | contract: LamboRebalanceOnUniwap | function: onMorphoFlashLoan | bug_class: mask-or-direction | group_key: LamboRebalanceOnUniwap | onMorphoFlashLoan | mask-or-direction
code_smells: _v3pool = uint256(uint160(uniswapPool)) | directionMask; branch tests exact equality.
description: The pool word ORs directionMask into the pool address and the branch tests exact equality, so a non-exact mask corrupts the pool word.

LEAD | contract: LamboToken | function: _update | bug_class: total-supply-unbounded-mint | group_key: LamboToken | _update | total-supply-unbounded-mint
code_smells: initialize mints 1e26 with no cap beyond _totalSupply==0.
description: LamboToken mints a fixed 1e26 with no further supply math. We did not find a precision path beyond the start-price issue.

FINDING | contract: LamboVEthRouter | function: getSellQuote | bug_class: quote-ignores-fee-order | group_key: LamboVEthRouter | getSellQuote | quote-ignores-fee-order
path: getSellQuote runs getAmountOut then subtracts fee; _sellQuote runs same
proof: x*100/10000 floors leave the remainder inside amountXOut; router collects 0 fee for x<100.
description: The sell fee truncates to zero for amounts below 100 wei, so the router takes no fee on dust sells.
fix: Round the sell fee up in both getSellQuote and _sellQuote.

LEAD | contract: LamboVEthRouter | function: _sellQuote | bug_class: owner-fee-sweep-to-eoa | group_key: LamboVEthRouter | _sellQuote | owner-fee-sweep-to-eoa
code_smells: fee sent to owner() by raw call with require(success); single multisign address.
description: The sell fee goes to a single owner address by raw call, so a rejecting owner blocks every sell. Admin configuration risk.

LEAD | contract: VirtualToken | function: _debt | bug_class: overflow-in-check | group_key: VirtualToken | _debt | overflow-in-check
code_smells: _update checks balanceOf(from) < value + _debt[from]; `to` accrues no debt.
description: The debt addition is checked and safe, but the check accounts debt only on the sender.
TOTAL: 6 findings, 8 leads
