# Blind A — dedup map (every raw entry gets exactly one disposition)
# Format: raw_id | agent | contract.function | class | disposition | target/code-ref
# Dispositions: KEEP (report), MERGE:<id> (absorbed into another kept item), REJECT:<code line>,
#              LEAD-DROP (unproven, no report), OUT-OF-SCOPE, DUP-EXACT

## GROUP 1: LamboToken clone re-initialization / factory clone reuse  → ASSERTED INVARIANT
access-control F2 | LamboToken.initialize unprotected-initializer | KEEP → A1
first-principles F1 | createLaunchPad freeze-vtoken-supply | REJECT: LamboFactory.sol:57 `quoteToken = Clones.clone(lamboTokenImplementation)` — verified OZ Clones.sol:39-55 uses `create` (nonce), NOT cloneDeterministic; every clone address is fresh and non-reusable. Re-deploying the same address is impossible, so the "same clone reinitialized / supply frozen" path does not exist.
access-control L7 (LamboToken init name-collision) | LEAD-DROP
access-control L14 (owner-not-set / re-init) | LEAD-DROP: guard LamboToken.sol:39 `require(_totalSupply == 0)`; LamboToken has no burn entry, so supply can never return to 0 after initialize. Re-init unreachable.
trust-gap L15 (uninitialized-clone-frontrun) | REJECT: LamboFactory.sol:57+60 clone+initialize are in the same call `_deployLamboToken`, no gap for attacker
trust-gap L16 (implementation-takeover) | LEAD-DROP (implementation holds nothing; unusable)

## GROUP 2: cashIn mints msg.value instead of amount → REAL (ERC20-underlying branch)
access-control F1 | cashIn incorrect-mint-amount | KEEP → A2 (primary)
access-control F2' | cashIn native-branch-mint-mismatch | MERGE:A2
math-precision F2 | cashIn mint-uses-msg-value | MERGE:A2
execution-trace L9 | cashIn mint-msgvalue-mismatch | MERGE:A2
asymmetry F3 | cashIn native-amount-refund-asymmetry | MERGE:A2
economic-security F4 | cashIn value-mint-mismatch | MERGE:A2
periphery F2 | cashIn wrong-mint-amount | MERGE:A2
boundary L6 | cashIn non-native-underpay-mint | MERGE:A2
boundary L7 | _transferAssetToUser native-sentinel-infinite-mint | REJECT: VirtualToken.sol:78 `_mint(msg.sender, msg.value)` + :74 `require(msg.value == amount)` on native branch — native path is consistent
economic-security L5 | cashIn reachability-unverified | MERGE:A2 (severity note: onlyWhiteListed)
invariant L1 | cashIn mint-amount-mismatch (native deploys) | MERGE:A2 (same code, reachability caveat)

## GROUP 3: _buyQuote refund off-by-one (−1 wei trap) / msg.value not fully refunded
execution-trace F2 | _buyQuote excess-eth-stuck | KEEP → A3 (1 wei per call)
math-precision F4 | _buyQuote unused-msg-value-stranded | MERGE:A3
math-precision L4 | refund-dust-misaccount | MERGE:A3
numerical-gap F1 | _buyQuote stuck-refund-eth | MERGE:A3
asymmetry F2 | _buyQuote native-refund-asymmetry | MERGE:A3
economic-security F1 | _buyQuote unrefunded-msg-value | MERGE:A3
first-principles F2 | _buyQuote eth-stuck-excess | MERGE:A3
access-control L5 | native-refund-rounding | MERGE:A3
flow-gap L2 | msg-value-excess-drain | MERGE:A3
boundary F1 | _buyQuote native-swap-fee-misaccount | REJECT: LamboVEthRouter.sol:152-153 `fee=(amountXIn*feeRate)/feeDenominator; amountXIn=amountXIn-fee` — fee is taken OUT of amountXIn, and refund compares against post-fee amountXIn+fee, so total booked = original msg.value. The "0.01 ETH kept" claim miscounts the fee twice.
boundary F2 | _buyQuote reflected-native-eth-spend | REJECT: LamboVEthRouter.sol:171 `cashIn{value: amountXIn}(amountXIn)` — cashIn require(msg.value == amount) at VirtualToken.sol:74 forces real value into the mint; router-held ETH can satisfy the payable call but the ETH comes from router balance legitimately only if router balance ≥ amountXIn — no profit extraction because cashIn requires msg.value==amount.
   → NOTE: this one is actually the "forced ETH" variant; router spend uses its own balance. Severe only if attacker can force ETH. Lead not finding. → LEAD-DROP-TO-B
boundary F4 | _buyQuote forced-eth-inflates-spend | LEAD-DROP-TO-B (selfdestruct-forced ETH; not proven, router has no sweep and refund always pays msg.sender; attacker gains nothing net)

## GROUP 4: createLaunchPadAndInitialBuy minReturn=0 → sandwich
execution-trace F3 | missing-slippage | KEEP → A4
economic-security F2 | fee-on-transfer-unaccounted (minReturn 0) | MERGE:A4
periphery L2 | _buyQuote missing-slippage-bound | MERGE:A4
boundary F3 | createLaunchPadAndInitialBuy msgvalue-not-linked-to-buyamount | REJECT: LamboVEthRouter.sol:149 `require(msg.value >= amountXIn)` + :180 refund — value-accounting exists; shortfall reverts the whole tx, factory state rolls back atomically. No separate bug.

## GROUP 5: rebalance direction inversion in _getTokenInOut
invariant F1 | _getTokenInOut inverted-swap-direction | KEEP → A5
rebalance L6 | _getTokenInOut underflow-balance-race | MERGE:A5
numerical-gap L2 | odd-target-rounding-drift | MERGE:A5
math-precision L7 | odd-sum-half-rounding | MERGE:A5
first-principles L4 | previewRebalance sload-stale-quote | MERGE:A5

## GROUP 6: rebalance profit not forwarded / permissionless keeper
trust-gap F1 | permissionless-profit-extraction | KEEP → A6 (permissionless + profit stuck)
trust-gap F2 | keeper-profit-retained-in-contract | MERGE:A6
execution-trace L11 | profit-measured-not-forwarded | MERGE:A6
math-precision L6 | profit-accounting-unchecked | MERGE:A6
economic-security L1 (extractProfit owner-drain) | LEAD-DROP (owner function; standard admin)
access-control L13 extractProfit | LEAD-DROP
access-control L12 arb-token-sweep | LEAD-DROP

## GROUP 7: rebalance swap with 0 minOut + decoded amountOut unused
economic-security F7 | rebalance unbounded-swap-no-slippage | KEEP → A7
periphery L3 | _executeBuy unvalidated-swap-output | MERGE:A7
access-control L8 | _executeBuy unvalidated-swap-output | MERGE:A7
invariant F2 | onMorphoFlashLoan ignored-slippage-param | MERGE:A7
invariant L2 | onMorphoFlashLoan under-approved-repayment | REJECT: LamboRebalanceOnUniwap.sol:86 `approve(morphoVault, assets)` then Morpho pulls assets+premium → allowance short on fee. verify: Morpho flashLoan requires repay assets+fee; approve only assets → transferFrom reverts unless contract holds extra WETH. Solid finding → actually KEEP as A8 (repayment shortfall) not reject.
   → RECLASSIFIED: KEEP → A8
   → re-examine: if profit>0 and contract holds WETH, it can repay from balance. A8 is about "approve exactly assets so fee cannot be paid from allowance" — real but mitigated by sitting WETH. → KEEP A8 moderate.

## GROUP 8: cashOut burns then external call (reentrancy)
execution-trace L10 | cashOut reentrancy-callback | LEAD-DROP (burn before send; onlyWhiteListed; no exploitable double-burn since state updated before call; CEI respected)

## GROUP 9: takeLoan debt blocks pool transfers / virtual liquidity free mint
economic-security F6 | _update debt-blocks-transfer | KEEP → A9
economic-security F8 | createLaunchPad quote-supply-drained | MERGE:A9 (root cause: pool's vETH is debt-locked but buyers' vETH redeemable)
economic-security L7 | takeLoan overflow-in-cap | REJECT: VirtualToken.sol:93 `loanedAmountThisBlock + amount <= MAX_LOAN_PER_BLOCK` — 0.8 checked arithmetic, revert on overflow is a DoS ceiling not a bypass
math-precision L9 | _debt overflow-in-check | REJECT: VirtualToken.sol:145 checked `value + _debt[from]` reverts on overflow.
math-precision F1 | _update debt-check-bypass | REJECT: VirtualToken.sol:145 — same line; transfer test IS on sender only, but the minted-to pool owns its debt and cannot transfer; a borrower transferring surplus is only possible if balance>debt, which takeLoan never creates (balance==debt). Claim requires pre-existing surplus → not reachable from takeLoan. REJECT with the line.
invariant L3 | repayLoan dead-repay-path | MERGE:A9 (documents that debt never clears)
asymmetry L3 | createLaunchPad sender-vs-recipient-debt-asymmetry | MERGE:A9
trust-gap L12 | loan-cumulative-not-repaid | MERGE:A9
economic-security L8 | createLaunchPad loan-never-repaid | MERGE:A9
access-control L1 | unvalidated-loan-amount | MERGE:A9

## GROUP 10: takeLoan per-block cap shared across factories (DoS)
numerical-gap F3 | takeLoan block-window-reset-race | KEEP → A10
math-precision F5 | loan-limit-per-block-off | MERGE:A10
economic-security F5 | takeLoan block-cap-shared | MERGE:A10
access-control L6 | per-block-cap-sybil | MERGE:A10
execution-trace L13 | per-block-limit-bypass | MERGE:A10

## GROUP 11: sell path double-fee / fee on output vs input
asymmetry F1 | _sellQuote swap-token-fee-inconsistency | LEAD-DROP: LamboVEthRouter.sol:129-133 cashOut(amountXOut) then fee=amountXOut*feeRate; user gets out-fee, owner gets fee. Sum = amountXOut. No double charge. Claim "pool never collected fee" is wrong: cashOut burns at vETH contract, fee is router's own ETH. → REJECT: lines 129-142 balance exactly.
economic-security F3 | _sellQuote spot-price-no-deadline | REJECT: sellQuote takes minReturn and enforces it at LamboVEthRouter.sol:134 `require(amountXOut >= minReturn, ...)` AFTER fee. Sell path has output protection; "no slippage" is false.
periphery L1 | _sellQuote missing-slippage-bound | REJECT: same line 134.
trust-gap F3 | _sellQuote paired-fee-asymmetry | LEAD-DROP (design asymmetry, not a bug: buy fee on input, sell fee on output, both disclosed)
sellQuote fee-to-owner-no-cap (trust-gap F16) | REJECT-as-dup: feeRate cap = feeDenominator is owner-config; documented admin risk, dup of updateFeeRate leads
access-control L11 fee-rate-without-bound | LEAD-DROP (owner trust)
execution-trace L5 fee-unsynchronized | LEAD-DROP (same owner-trust fee-rate gap as access-control L11; no exploitable path — fee is set at init and only owner can change, see LamboVEthRouter.sol:58-60)
trust-gap L14 fee-recipient-in-flight | LEAD-DROP
math-precision L10 owner-fee-sweep-to-eoa | LEAD-DROP
access-control L4 fee-transfer-to-owner | LEAD-DROP (require(success) reverts → not exploitable, just liveness)

## GROUP 12: UniswapV2Library pairFor wrong init code hash
periphery F1 | pairFor wrong-init-code-hash | KEEP → A11
execute-trace L1 no-pool-revert | MERGE:A11
access-control L3 unverified-partner-pool | MERGE:A11

## GROUP 13: LamboFactory mint/transfer ordering (IPool.mint after transfer)
execution-trace F1 | createLaunchPad pool-mint-recipient-ignored | REJECT: LamboFactory.sol:75-79 `safeTransfer(pool, TOTAL_AMOUNT...)` then `IPool(pool).mint(address(this))` — verified lib/v2-core/contracts/UniswapV2Pair.sol:112-114 mint reads `balanceOf(this).sub(reserve)`, so transferring FIRST is exactly the required order; the claim "mint sees zero balance" inverts reality. REJECT line 75.
flow-gap F1 | createLaunchPad fee-on-transfer-balance-mismatch | KEEP → A12 (fee-on-transfer quote token mis-accounting is a genuine residual risk of raw safeTransfer)
periphery L11 (createLaunchPad unbound-virtual-amount) | MERGE:A9
first-principles L2 (total-supply coupling / start price) | LEAD-DROP (design)

## GROUP 14: rebalance flash-loan callback trust / mask parsing
economic-security F9 | unverified-flashloan-callback | REJECT: LamboRebalanceOnUniwap.sol:72 `require(msg.sender == address(morphoVault))` — only Morpho can call, and Morpho calls the flashLoan initiator (this contract). Path closed.
trust-gap F17 | profit-check-bypass | REJECT: same line 72 + rebalance :62 nonReentrant.
periphery L5 | onMorphoFlashLoan unchecked-pool-encoding | KEEP → A13 (mask OR corrupts pool word for non-standard masks)
boundary L3 | rebalance directionmask-unvalidated | MERGE:A13
invariant L4 | direction-mask-passthrough | MERGE:A13
math-precision L8 | mask-or-direction | MERGE:A13
asymmetry L4 | direction-mask-branch-asymmetry | MERGE:A13
execution-trace L14 direction-mask-parse | MERGE:A13

## GROUP 15: rebalance buy/sell fixed 1:1 vETH↔ETH assumption
economic-security F10 | _executeBuy unaccounted-eth-return | KEEP → A14
economic-security F11 | _executeSell fixed-ratio-assumption | MERGE:A14
first-principles F3 | rebalance unsigned-profit-underflow | REJECT: LamboRebalanceOnUniwap.sol:67 `profit = balanceAfter - balanceBefore` — 0.8 checked subtraction REVERTS on loss, which is the intended fail-safe (flash loan must not lose money). Reverting is correct behavior, not a bug.

## GROUP 16: low-severity precision / misc
math-precision F3 | getBuyQuote fee-rounding-mismatch | LEAD-DROP (dust <100 wei, no economic loss; sub-threshold)
math-precision F6 | getSellQuote quote-ignores-fee-order | LEAD-DROP (same dust)
first-principles F4 | _buyQuote swap-FOT-mismatch | REJECT: vETH is the platform's own ERC20 (no fee-on-transfer); pair K-check with 997/1000 is applied via getAmountOut inputs which match the transferred amountXIn. No mismatch for non-FOT vETH.
   → re-check: router transfers amountXIn vETH AFTER fee removed from amountXIn; pair receives amountXIn; getAmountOut used amountXIn → consistent. REJECT.
flow-gap L3 _executeBuy unswapped-veth-stuck | MERGE:A14
flow-gap L4 takeLoan debt-funded-pool-seed | MERGE:A9
invariant L5 repayLoan dead | MERGE:A9
numerical-gap F2 createLaunchPadAndInitialBuy excess-eth-stuck-create | REJECT: LamboVEthRouter.sol:56 `_buyQuote(quoteToken, buyAmount, 0)` after factory already spent virtualLiquidityAmount from msg.value? verify: createLaunchPad is called on factory which pulls nothing from router here (takeLoan mints). Then _buyQuote uses msg.value; require(msg.value>=buyAmount). Caller must send >= buyAmount; virtualLiquidityAmount is minted not paid. So one msg.value only covers buyAmount. Claim of "two costs from one value" false → REJECT.
access-control L2 missing-whiteList-on-quote | LEAD-DROP (router→factory path, factory enforces its own whitelist at :41; vETH always whitelisted)
access-control L10 addVTokenWhiteList zero-address | LEAD-DROP
execution-trace L4 stale-allowance-takeover | LEAD-DROP (standard ERC20 approval semantics, not a contract bug)
boundary L4 onMorphoFlashLoan flashloan-profit-unchecked | MERGE:A6
boundary L5 createLaunchPad pool-transfer-to-zero | MERGE:A15a (supports: LP burn-to-zero only works because this pair uses v2-core safe-math ERC20 that permits to=0 — NOT a bug)
   → REJECT-as-bug: lib/v2-core/contracts/UniswapV2ERC20.sol:57-61 `_transfer` has no to!=0 check and uses .sub/.add; and UniswapV2Pair.sol:121 `_mint(address(0), MINIMUM_LIQUIDITY)` proves to=0 is legal for this pair. So LamboFactory.sol:80 does NOT revert. Withdrawn.
economic-security L6 lp-burn-noop | MERGE:A15a (same — no bug)
   → withdrawn with L5.
economic-security L9 uniswap-v2-interface-mismatch | LEAD-DROP (interface-only, IPool cast to pair address; runtime call shape matches UniswapV2 pair for mint/swap)
access-control L15 virtual-amount-unused | MERGE:A9
execution-trace L12 clone-predictable | LEAD-DROP
execution-trace L15 direction-mask | MERGE:A13
trust-gap L13 profit-skew-by-direction | MERGE:A6
first-principles L3 debt-bypass-via-self-transfer | REJECT: VirtualToken.sol:145 (as above)
invariant L6 takeLoan debt-funded-pool-seed | MERGE:A9
