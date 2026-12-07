## Batch 2 (invariant, boundary, flow-gap)

### invariant
FINDING | _getTokenInOut | inverted-swap-direction | LamboRebalanceOnUniwap
path: previewRebalance -> _getTokenInOut picks surplus size as amountIn but assigns tokenIn/tokenOut to the under-weighted token
proof: pool wethBal=10, vethBal=30, target=20. vethBal>target true, amountIn=10 (a vETH surplus) but code sets tokenIn=weth/tokenOut=veth. Intended: sell 10 vETH for WETH. directionMask=(tokenIn==weth)=_BUY_MASK so contract buys vETH while vETH over-weighted.
description: _getTokenInOut sets tokenIn to the scarce token while amountIn is the surplus token amount, so rebalance trades the wrong direction.
fix: Set tokenIn to the surplus token so the swap sells the imbalanced token.

FINDING | onMorphoFlashLoan | ignored-slippage-param | LamboRebalanceOnUniwap
path: searcher front-runs permissionless rebalance -> callback decodes amountOut but passes 0 as min output to uniswapV3SwapTo -> rebalance only requires profit>0 (1 wei) -> searcher back-runs
proof: onMorphoFlashLoan decodes (directionMask, amountIn, amountOut) at line 1126, but _executeBuy calls uniswapV3SwapTo(address(this), amountIn, 0, pools) (line 1147) and _executeSell same with 0 (line 1166). Decoded amountOut never reaches the swap. rebalance checks only profit>0 (line 1121).
description: The callback decodes amountOut but swaps with a zero minimum output, so a searcher who trades around rebalance keeps the expected profit.
fix: Pass the decoded amountOut (with a slippage margin) as the minimum output.

LEAD | cashIn | mint-amount-mismatch | VirtualToken : non-native underlying pulls `amount` tokens but mints `msg.value` (0). Deployment uses native ETH so ERC20 variant unreachable in-scope.
LEAD | onMorphoFlashLoan | under-approved-repayment | LamboRebalanceOnUniwap : approves exactly `assets` to morphoVault; a nonzero flash fee pulls assets+premium > allowance and reverts.
LEAD | repayLoan | dead-repay-path | VirtualToken : repayLoan marked unused, no caller; _debt[pool] never decreases.
TOTAL: 2 findings, 3 leads

### boundary
FINDING | _buyQuote | native-swap-fee-misaccount | LamboVEthRouter
proof: feeRate=100 (1%), amountXIn=1 ether, msg.value=1 ether. fee=0.01 ether sent to owner. amountXIn becomes 0.99 ether. cashIn{value:0.99 ether} mints 0.99e18 vETH. Router keeps remaining 0.01 ether. refund branch (line 924, `msg.value > amountXIn+fee+1`) never runs.
description: The router keeps 0.01 ether of each buyQuote when the caller sends exactly the input amount, because the fee leaves without a refund.
fix: Refund the full msg.value remainder after the fee, and check msg.value == amountXIn.

FINDING | _buyQuote | reflected-native-eth-spend | LamboVEthRouter
proof: After a prior buyQuote leaves 1 ether in router, attacker calls buyQuote(quote,1 ether,0) with msg.value=amountXIn=1 ether. require(msg.value>=amountXIn) passes. fee goes to owner. refund sends back 0. Attacker value delta ~1 wei while swap uses 0.99 ether.
description: An attacker calls buyQuote with no value while the router holds ETH, so the router pays the swap from its balance.
fix: Require msg.value == amountXIn exactly.

FINDING | createLaunchPadAndInitialBuy | msgvalue-not-linked-to-buyamount | LamboVEthRouter
proof: Caller sends msg.value=1 ether, buyAmount=100 ether. createLaunchPad runs first and succeeds. _buyQuote then hits require(msg.value>=amountXIn) and reverts whole call. No check before the launch.
description: The function does not check msg.value covers buyAmount before creating the launchpad, so a small value reverts after the factory ran.
fix: Require msg.value >= buyAmount at the start of the function.

FINDING | _buyQuote | forced-eth-inflates-spend | LamboVEthRouter
proof: require compares only msg.value with the amountXIn argument, not the router's actual ETH delta. Attacker forces ETH in with selfdestruct then calls buyQuote(quote,1 ether,0) with msg.value=1 ether.
description: The router pays for the swap from its own ETH balance and checks only the msg.value argument, so forced ETH lets an attacker buy cheap.
fix: Compare router ETH balance before and after and require the delta equals amountXIn+fee.

LEAD | cashIn | non-native-underpay-mint | VirtualToken : ERC20 branch pulls amount, mints msg.value; main deployment native so unexploitable.
LEAD | _transferAssetToUser | native-sentinel-infinite-mint | VirtualToken : NATIVE sentinel branches to call{value:} but cashIn mints msg.value; placeholder underlying unconfirmed.
LEAD | rebalance | directionmask-unvalidated | LamboRebalanceOnUniwap : rebalance public takes directionMask/amountIn freely; mask not limited to two constants.
LEAD | onMorphoFlashLoan | flashloan-profit-unchecked | LamboRebalanceOnUniwap : approve assets to Morpho without balance check; profit>0 only after swap.
LEAD | createLaunchPad | pool-transfer-to-zero-address | LamboFactory : safeTransfer(address(0), balance) depends on pair allowing zero-recipient transfer.
TOTAL: 4 findings, 5 leads

### flow-gap
FINDING | createLaunchPad | fee-on-transfer-balance-mismatch | LamboFactory
seam: execution x periphery
proof: IERC20(quoteToken).safeTransfer(pool, TOTAL_AMOUNT_OF_QUOTE_TOKEN) at LamboFactory.sol line 75. If a fee-bearing quote token is whitelisted, pool receives amount-fee, IPool(pool).mint at line 79 books the short balance. Normal LamboToken path safe.
description: The factory sends the quote token to the pool by raw transfer, so a fee-charging quote token leaves the pool with less than the reserve the curve expects.
fix: Measure the pool balance before and after the transfer and pass the received amount.

LEAD | _buyQuote | msg-value-excess-drain | LamboVEthRouter : refund if msg.value > amountXIn+fee+1 pays back that minus 1, keeps 1 wei per call; reclaim path unproven.
LEAD | _executeBuy | unswapped-veth-stuck | LamboRebalanceOnUniwap : converts only address(this).balance-initialBalance to WETH, never verifies swap returned enough.
LEAD | takeLoan | debt-funded-pool-seed | VirtualToken : mints virtualLiquidityAmount to pool, books _debt[pool], never repaid.
TOTAL: 1 findings, 3 leads

## Batch 3 (first-principles, numerical-gap, asymmetry)

### first-principles
FINDING | createLaunchPad | freeze-vtoken-supply | LamboFactory
proof: Clones.clone fixed address; initialize only blocks when _totalSupply>0. Any caller burns clone supply back to 0 via transfer(address(0),TOTAL), next createLaunchPad redeploys same clone and mints 1e26 again; UniswapV2 createPair(vETH,quoteToken) reverts because pair exists.
description: The factory redeploys an already-used clone address, so one attacker can freeze a token name and block its launch.
fix: Use Clones.cloneDeterministic with a unique salt, or check the clone address has no code.

FINDING | _buyQuote | eth-stuck-excess | LamboVEthRouter
proof: Refund branch runs only when msg.value > amountXIn+fee+1. Excess of exactly 1 wei stays in router. receive() empty, no sweep.
description: The router keeps the ETH that exceeds the input by 1 wei, and no function sends it back.
fix: Change condition to msg.value > amountXIn+fee and refund msg.value-amountXIn-fee.

FINDING | rebalance | unsigned-profit-underflow | LamboRebalanceOnUniwap
proof: profit = balanceAfter - balanceBefore unchecked uint256 subtraction; a loss path underflows and reverts.
description: The profit subtraction underflows and reverts, so a rebalance that loses WETH cannot finish.
fix: Use a checked compare (balanceAfter >= balanceBefore) before computing profit.

FINDING | _buyQuote | swap-FOT-mismatch | LamboVEthRouter
proof: Router moves amountXIn-f vETH to the pair (fee f leaves first). UniswapV2 K check requires balance0Adjusted*balance1Adjusted >= reserve0*reserve1*1000^2. Balance differs from reserve by f so the swap reverts for any nonzero fee.
description: The fee leaves the router before the swap, so the pair K check fails and every buy with a nonzero fee reverts.
fix: Send the full amountXIn vETH to the pair, or take the fee from the output.

LEAD | initialize | reinitializable-clone | LamboToken : init guard checks supply not flag; burn back to 0 re-opens init.
LEAD | _update | debt-bypass-via-self-transfer | VirtualToken : mint credits `to` before _increaseDebt; cap only on block limit.
LEAD | onMorphoFlashLoan | direction-mask-passthrough | LamboRebalanceOnUniwap : no check for _BUY_MASK/_SELL_MASK, any value runs sell.
LEAD | previewRebalance | sload-stale-quote | LamboRebalanceOnUniwap : _getTokenInOut tokenIn=weth in vethBalance>target branch, quote can be stale.
TOTAL: 4 findings, 4 leads

### numerical-gap
FINDING | _buyQuote | stuck-refund-eth | LamboVEthRouter
path: buyer sends msg.value > amountXIn -> fee subtracted from amountXIn before refund check -> fee portion neither swapped nor refunded
proof: feeRate=100, amountXIn=1e6, fee=1e4, amountXIn=990000. msg.value=1e6. Condition 1e6 > 990000+10000+1 false, no refund. msg.value=1e6+2 > 1e6+1 -> refund=1, 1 wei stays.
description: The buy subtracts the fee from amountXIn before the refund check, so msg.value above the fee is not returned and dust stays in the router.
fix: Keep the gross input in a separate variable for the refund check.

FINDING | createLaunchPadAndInitialBuy | excess-eth-stuck-create | LamboVEthRouter
proof: virtualLiquidityAmount=1 ether, buyAmount=1 ether, feeRate=100 -> msg.value=2 ether. _buyQuote refunds 2e18-0.99e18-0.01e18-1 = ~0.9999e18, covering the 1 ether for createLaunchPad; the split the caller intended is not honored.
description: The function takes one msg.value for two costs and refunds only against buyAmount.
fix: Require msg.value == virtualLiquidityAmount + buyAmount + fee, or refund unused explicitly.

FINDING | takeLoan | block-window-reset-race | VirtualToken
proof: MAX_LOAN_PER_BLOCK=300 ether. Block N: factory A takeLoan 300 ether -> loanedAmountThisBlock=300e18. Factory B takeLoan 1 -> 300e18+1 > cap -> reverts. Reset is per-block not per-pad.
description: The block loan cap is shared by every factory, so one launch that uses the full 300 ether blocks all others in the same block.
fix: Track per-block loan per factory or scale the cap with the number of valid factories.

LEAD | initialize | zero-supply-reinit | LamboToken : guard checks supply not flag; no burn path today.
LEAD | _getTokenInOut | odd-target-rounding-drift | LamboRebalanceOnUniwap : targetBalance truncates 1 wei; preview uses same value.
TOTAL: 3 findings, 2 leads

### asymmetry
FINDING | _sellQuote | swap-token-fee-inconsistency | LamboVEthRouter
proof: _sellQuote:858-859 quote getAmountOut has no percentage fee; 874-875 fee=amountXOut*feeRate/10000; amountXOut-=fee. Pool swap (862-868) never repays a fee to pool but cashOut(amountXOut) burns full output. getSellQuote:823-824 mirrors the deducted quote.
description: The sell path charges feeRate to the user, and the owner also receives the same amount from tokens the pool never collected.
fix: Deduct the fee once from vETH output before cashOut.

FINDING | _buyQuote | native-refund-asymmetry | LamboVEthRouter
proof: _buyQuote:891 require msg.value>=amountXIn, 922-925 refunds msg.value-amountXIn-fee-1. amountXIn=1 ETH, msg.value=2 ETH: after fee 0.99, refund only for msg.value>0.99+0.01+1 wei, so 1 ETH surplus retained.
description: A buyer who sends more ETH than amountXIn loses the surplus, because the function does not refund above amountXIn plus fee.
fix: Refund msg.value-amountXIn-fee to msg.sender unconditionally.

FINDING | cashIn | native-amount-refund-asymmetry | VirtualToken
proof: _transferAssetFromUser:1057-1062 reverts only if msg.value<amount (native), no refund. cashIn:1006-1011 requires msg.value==amount, mints msg.value not amount. ERC20 underlying mints 0.
description: The cashIn function mints msg.value in both branches, so an ERC20-underlying VirtualToken mints zero tokens.
fix: Mint amount in both branches.

FINDING | _executeBuy | approval-clobber-symmetry | LamboRebalanceOnUniwap
proof: 1179 weth.approve(OKXTokenApprove, amountIn), 1198 veth.approve(OKXTokenApprove, amountIn), 1172 weth.approve(morphoVault, assets). OKX allowance never reset to 0.
description: The rebalance approves the OKX router for WETH and vETH and never resets the allowance, so the router can spend leftover balances.
fix: Reset the OKXTokenApprove allowance to zero after each swap.

LEAD | rebalance | profit-check-vs-simulation-asymmetry | LamboRebalanceOnUniwap : previewRebalance result from quoter only, execution from WETH balance; can disagree.
LEAD | getBuyQuote | quote-fee-vs-execution-symmetry | LamboVEthRouter : preview and execution deduct feeRate at different stages.
LEAD | createLaunchPad | sender-vs-recipient-debt-asymmetry | LamboFactory : takeLoan mints to pool and _increaseDebt(to), never repaid.
LEAD | onMorphoFlashLoan | direction-mask-branch-asymmetry | LamboRebalanceOnUniwap : any directionMask other than buy mask routes to sell with corrupted pool field.
TOTAL: 4 findings, 4 leads

## Batch 4 (economic-security, periphery, trust-gap)

### economic-security
FINDING | _buyQuote | unrefunded-msg-value | LamboVEthRouter
proof: refund branch only fires when value > amountXIn+fee+1, sends value-(amountXIn+fee+1) back, leaves 1 wei per call in router. receive() holds it; no sweep.
description: The router keeps 1 wei of the buyer's ETH on every buy, and no function returns the built-up balance.
fix: Refund msg.value-amountXIn-fee with no stray -1.

FINDING | createLaunchPadAndInitialBuy | fee-on-transfer-unaccounted | LamboVEthRouter
proof: Caller sends msg.value=5 ETH, buyAmount=1 ETH, minReturn hardcoded 0, sandwich reduces amountYOut arbitrarily.
description: The launch-and-buy path sets the minimum output to zero, so an attacker trades around it and takes the buyer's output.
fix: Pass a caller-supplied minReturn into createLaunchPadAndInitialBuy.

FINDING | _sellQuote | spot-price-no-deadline | LamboVEthRouter
proof: reserveIn=1e18 quote, reserveOut=1e18 vETH. Victim sells 1e18 quote -> ~0.4987e18 vETH. Attacker first sells 1e18 -> reserveOut ~0.6657e18; victim gets ~0.3995e18; attacker nets ~0.099e18 minus fee.
description: The sell price comes from the current pool balance, so an attacker trades before the victim and takes the difference.
fix: Require a caller-supplied minimum output and read reserves atomically.

FINDING | cashIn | value-mint-mismatch | VirtualToken
proof: ERC20 underlying: _transferAssetFromUser pulls `amount`, _mint(msg.sender, msg.value) mints 0. Requires whitelist. Compromised/errored whitelisted caller sends cashIn{value:1 ether}(0): transfers 0 USDC, mints 1e18 vETH worth 1 ETH at cashOut.
description: The cashIn mint uses msg.value while the ERC20 branch pulls amount, so a caller with zero-value mints free vETH.
fix: Mint amount (not msg.value) and require msg.value==0 on the ERC20 branch.

LEAD | cashIn | reachability-unverified | VirtualToken : mint source differs between branches but caller limited to whitelist.
FINDING | _update | debt-blocks-transfer | VirtualToken
proof: takeLoan(pool,1e18): pool balance=1e18, _debt[pool]=1e18. Pool must send 1e18 vETH to a buyer -> value+debt=2e18 > 1e18 -> revert. Every sell reverts.
description: takeLoan records a debt equal to the minted amount, so the pool cannot transfer the vETH and every sell reverts.
fix: Do not record debt for the pool's virtual liquidity.

FINDING | takeLoan | block-cap-shared | VirtualToken
proof: Attacker calls createLaunchPad(virtualLiquidityAmount=300e18) once -> loanedAmountThisBlock=300e18, victim createLaunchPad same block reverts.
description: One caller consumes the whole per-block loan limit, so every other launch in that block reverts.
fix: Do not cap loaned amount per block for legitimate factories.

LEAD | takeLoan | overflow-in-cap | VirtualToken : cap sums unbounded amounts; Solidity 0.8 reverts on overflow.
FINDING | repayLoan | debt-bypass-via-transfer | VirtualToken
proof: to has balance=1e18, debt=0.2e18. repayLoan(to,0.2e18): _burn needs balance 0.2e18 >= 0.2e18+0.2e18=false -> revert. Debt permanently stuck.
description: The balance check counts the debt again at burn time, so a loan recipient can never repay and its vETH stays locked.
fix: Exempt debt repayment burns from the value+_debt check, or clear debt before the burn.

LEAD | createLaunchPad | uniswap-v2-interface-mismatch | LamboFactory : IPool has metadata()/claimFees()/stable() that UniswapV2 pair lacks.
LEAD | createLaunchPad | lp-burn-noop | LamboFactory : LP transferred to address(0), relies on pair allowing zero recipient.
FINDING | createLaunchPad | quote-supply-drained | LamboFactory
proof: pool = 300e18 vETH + 1e26 quote. Attacker buys large share then sells back; vETH loaned via takeLoan mints 1:1, cashOut 1:1; attacker recovers ~300 ETH, pool holds worthless quote.
description: takeLoan mints vETH at no cost into a thin pool, so an attacker buys and sells back to take the loaned vETH.
fix: Require real collateral or a burn-and-repay step for the loaned virtual liquidity.

LEAD | createLaunchPad | loan-never-repaid | LamboFactory : takeLoan mints to pool, no path calls repayLoan.
FINDING | onMorphoFlashLoan | unverified-flashloan-callback | LamboRebalanceOnUniwap
proof: flashLoan invokes the caller's callback, not this contract. Attacker must be the rebalance contract to reach onMorphoFlashLoan. Not reachable directly.
description: The callback trusts data fully, but only Morpho can invoke it and only through rebalance, so no external trigger was proven.
fix: Add an in-progress flag set only during rebalance's own flashLoan.
FINDING | rebalance | unbounded-swap-no-slippage | LamboRebalanceOnUniwap
proof: uniswapV3SwapTo(...,0,pools). Attacker front-runs moving V3 price 20%, keeper's swap executes 20% worse, profit~0 -> revert or keeper pays. amountOut never checked.
description: The rebalance ignores the caller's amountOut and passes zero minimum, so an attacker moves the pool and takes the keeper's value.
fix: Pass amountOut as minReturn in uniswapV3SwapTo.
FINDING | _executeBuy | unaccounted-eth-return | LamboRebalanceOnUniwap
proof: uniswapV3SwapTo treated as vETH then cashOut(uniswapV3AmountOut). If veth != 1:1 ETH due to fee the contract loses the fee silently.
description: The buy leg treats the V3 output as vETH and cashes it out 1:1, so any price gap stays in the contract or reverts.
fix: Quote and enforce the vETH/ETH ratio.
FINDING | _executeSell | fixed-ratio-assumption | LamboRebalanceOnUniwap
proof: _executeSell(10 WETH): swap returns e.g. 9.8 WETH, approve morpho 10 WETH but only 9.8 -> repay fails or pays from balance.
description: The sell leg assumes vETH redeems 1:1 for WETH, so any gap leaves the repayment short and reverts.
fix: Repay only the flash-loan amount from the swapped output.
LEAD | _executeBuy | hardcoded-dependency-address | LamboRebalanceOnUniwap : approve(OKXTokenApprove, amountIn) grants third-party allowance.
FINDING | onMorphoFlashLoan | profit-check-bypass | LamboRebalanceOnUniwap
proof: msg.sender==morphoVault required; morphoVault.flashLoan(caller=attacker) calls attacker's callback, not this one. Rebalance must call flashLoan itself. No re-entry found.
description: The callback trusts data without an in-progress flag, but Morpho calls only the flash-loan caller, so the path stays closed.
fix: Set a rebalancing flag around the flashLoan call.
LEAD | _executeBuy | zero-mint-free-veth | LamboRebalanceOnUniwap : cashOut(0) no-op, profit check still reverts.
LEAD | initialize | uninitialized-clone-frontrun | LamboToken : implementation has _totalSupply==0 after construction, anyone can init it; not a clone so worthless.
FINDING | initialize | no-access-control-init | LamboToken
proof: Clones.clone + initialize atomic in _deployLamboToken, no gap. Implementation init yields useless tokens.
description: initialize has no access control, but the factory deploys and initializes in one call, so no attacker reaches a clone first.
fix: Guard initialize with onlyFactory or the deployer.
LEAD | initialize | implementation-takeover | LamboToken : implementation open to one-time initialize but never backs a pool.
FINDING | sellQuote | fee-to-owner-no-cap | LamboVEthRouter
proof: feeRate=10000, amountXOut~0.5e18, fee=0.5e18, seller receives 0, owner gets 0.5e18. minReturn>0 reverts.
description: The owner sets the fee to 100 percent, and every seller who passes a zero minimum receives nothing.
fix: Cap feeRate to a small maximum in updateFeeRate.
LEAD | getBuyQuote | quote-vs-exec-mismatch | LamboVEthRouter : quote and execution read reserves at different times.
LEAD | createLaunchPad | whitelist-token-induced-revert | LamboFactory : factory whitelist and vToken factory whitelist independent.
TOTAL: 12 findings, 8 leads

### periphery
FINDING | pairFor | wrong-init-code-hash | UniswapV2Library
proof: constant 0x96e8ac...845f is the Sushiswap LP init code hash. If the pool factory returns real UniswapV2 pairs, keccak(UniswapV2Pair creation code) != that value, pairFor returns an address with no code, getReserves reverts.
description: The library hardcodes the Sushiswap pair init code hash, so pairFor derives a wrong address and every reserve read fails.
fix: Read the init code hash from the deployed pair or confirm the factory deploys Sushiswap pairs.

FINDING | cashIn | wrong-mint-amount | VirtualToken
proof: underlyingToken != NATIVE: _transferAssetFromUser transfers amount, _mint(msg.sender, msg.value) runs; cashIn non-payable here so msg.value 0; caller pays amount and receives zero vETH.
description: In the ERC20 branch cashIn mints msg.value instead of amount, so the caller pays tokens and receives zero vETH.
fix: Mint amount on both branches.

FINDING | cashOut | solvency-ignored-withdraw | VirtualToken
proof: cashOut burns amount then _transferAssetToUser(amount), no reserve check in ERC20 branch. Early holder burns vETH and receives full underlying; last holder's transfer reverts on insufficient balance.
description: cashOut pays one unit of the underlying per vETH burnt and checks no reserve, so early callers drain the backing of later holders.
fix: Limit cashOut to the available underlying balance or enforce a solvency ratio.

LEAD | _sellQuote | missing-slippage-bound | LamboVEthRouter : output from live reserves, no pre-trade snapshot.
LEAD | _buyQuote | missing-slippage-bound | LamboVEthRouter : createLaunchPadAndInitialBuy passes minReturn 0.
LEAD | _executeBuy | unvalidated-swap-output | LamboRebalanceOnUniwap : minReturn 0, amountOut never checked.
LEAD | rebalance | unvalidated-directions | LamboRebalanceOnUniwap : any value except 2^255 runs sell.
LEAD | onMorphoFlashLoan | unchecked-pool-encoding | LamboRebalanceOnUniwap : _v3pool = uint160(uniswapPool) | directionMask.
LEAD | _deployLamboToken | front-run-initialize | LamboFactory : clone address predictable before tx lands.
LEAD | createLaunchPad | unbound-virtual-amount | LamboFactory : virtualLiquidityAmount no upper bound up to 300 ether cap.
LEAD | _getTokenInOut | underflow-balance-race | LamboRebalanceOnUniwap : swap side from live balances, caller moves pool between preview and rebalance.
TOTAL: 3 findings, 8 leads

### trust-gap
FINDING | rebalance | permissionless-profit-extraction | LamboRebalanceOnUniwap
proof: rebalance external with only nonReentrant, no access modifier. Forwards abi.encode(directionMask,...) to onMorphoFlashLoan which runs _executeBuy with hard-coded minOut 0 in uniswapV3SwapTo(...,0,pools). amountIn fully attacker-chosen.
description: Any caller starts a flash loan and controls the swap size, so they sandwich their own trade and keep the profit.
fix: Add a keeper role or owner check to rebalance, and pass a real minimum output.

FINDING | rebalance | keeper-profit-retained-in-contract | LamboRebalanceOnUniwap
proof: profit=balanceAfter-balanceBefore, only require(profit>0); nothing sends profit to caller. Only exit is onlyOwner extractProfit(to,token).
description: A caller runs a profitable rebalance and gets nothing, and the owner later sends all profit to any address.
fix: Send profit to the caller or a fixed treasury in the same call.

FINDING | _sellQuote | paired-fee-asymmetry | LamboVEthRouter
proof: _sellQuote cashOut(amountXOut) full, then fee=amountXOut*feeRate/feeDenominator, user gets amountXOut-fee. _buyQuote fee taken from ETH input then swap runs. getBuyQuote subtracts feeRate from input then getAmountOut, differs from on-chain buy path.
description: The sell fee comes from the vETH output, but the buy fee comes from the ETH input, so a round trip charges twice on different bases.
fix: Charge the fee on one base for both directions.

LEAD | _executeBuy | profit-skew-by-direction | LamboRebalanceOnUniwap : profit check reads WETH balance only, direction chooses accounting side.
LEAD | createLaunchPad | loan-cumulative-not-repaid | LamboFactory : each launch mints pool debt no path repays.
LEAD | _buyQuote | fee-recipient-in-flight | LamboVEthRouter : owner() read at execution, no accrual checkpoint.
TOTAL: 3 findings, 3 leads
