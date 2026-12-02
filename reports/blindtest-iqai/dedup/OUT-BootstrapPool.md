## DESTINATIONS
RECORD 1 | BootstrapPool|getAmountOut|missing-token-in-branch | MERGED
RECORD 2 | BootstrapPool|buy|phantom-reserve-accounting | MERGED
RECORD 3 | BootstrapPool|getAmountIn|divisor-underflow | MERGED
RECORD 4 | BootstrapPool|buy|fee-accounting-rounding-drain | MERGED
RECORD 5 | BootstrapPool|kill|fee-sweep-reverts-after-rounding | LEAD
RECORD 6 | BootstrapPool|buy|recipient-parameter-forwards | LEAD
RECORD 7 | BootstrapPool|maxSwapAmount|unaccounted-phantom-in-cap | MERGED
RECORD 8 | BootstrapPool|buy|fee-accounting-rounding-drain | MERGED
RECORD 9 | BootstrapPool|getAmountIn|wrong-reserve-direction | LEAD
RECORD 10 | BootstrapPool|phantomAmount|precision-loss | LEAD
RECORD 11 | BootstrapPool|moveLiquidity|misattributed-to-liquiditymanager | LEAD
RECORD 12 | BootstrapPool|buy|fee-accounting-rounding-drain | MERGED
RECORD 13 | BootstrapPool|getAmountIn|divisor-underflow | MERGED
RECORD 14 | BootstrapPool|sweepFees|callable-by-anyone | LEAD
RECORD 15 | BootstrapPool|buy|fee-accounting-rounding-drain | MERGED
RECORD 16 | BootstrapPool|sell|fee-accounting-inflation | LEAD
RECORD 17 | BootstrapPool|getReserves|reserve-drift-sandwich | LEAD
RECORD 18 | BootstrapPool|kill|permissionless-liquidity-move | LEAD
RECORD 19 | BootstrapPool|kill|direct-owner-manager-mismatch | LEAD
RECORD 20 | BootstrapPool|buy|fee-accounting-rounding-drain | MERGED
RECORD 21 | BootstrapPool|addLiquidityToFraxswap|misattributed-to-liquiditymanager | LEAD
RECORD 22 | BootstrapPool|maxSwapAmount|unaccounted-phantom-in-cap | MERGED
RECORD 23 | BootstrapPool|buy|fee-accounting-rounding-drain | MERGED
RECORD 24 | BootstrapPool|getPrice|phantom-inclusion-in-migration-price | LEAD
RECORD 25 | BootstrapPool|maxSwapAmount|unaccounted-phantom-in-cap | MERGED
RECORD 26 | BootstrapPool|maxSwapAmount|unaccounted-phantom-in-cap | MERGED

## FINDINGS

<!--F key=BootstrapPool|getAmountOut|missing-token-in-branch conf=75 kind=FINDING agents=1-->
[75] **Unknown Input Token Leaves Reserves Zero and Reverts**

`BootstrapPool.getAmountOut` · Confidence: 75

**Description**
`getAmountOut` sets `_reserveIn` and `_reserveOut` only when `_tokenIn` is the currency token or the agent token. For any other token both values stay zero. The caller then hits the zero-reserve require and the call reverts with no named error. An integrator that passes a wrong token cannot tell the cause. No funds move; the impact is a mislabelled or silent failure, not a loss.

**Proof**
- BootstrapPool.sol:145-149 — branches cover only `address(currencyToken)` and `address(agentToken)`; there is no `else`.
- BootstrapPool.sol:150 — `require(_amountIn > 0 && _reserveIn > 0 && _reserveOut > 0);` reverts on a zero reserve.
- No `else revert` exists, so the failure path is the generic require.

**Fix**
```diff
         } else if (_tokenIn == address(agentToken)) {
             (_reserveOut, _reserveIn) = getReserves();
+        } else {
+            revert InvalidToken();
         }
```
<!--/F-->

<!--F key=BootstrapPool|buy|phantom-reserve-accounting conf=75 kind=FINDING agents=1-->
[75] **Phantom Amount Inflates Sell-Side Reserve Above Held Currency**

`BootstrapPool.buy` · Confidence: 75

**Description**
`getReserves` returns `phantomAmount + currencyToken.balanceOf(this) - currencyTokenFeeEarned`. `phantomAmount` is virtual currency the pool does not hold. The buy and sell curve (through `getAmountOut`) prices agent-token sells against this inflated currency reserve, so a seller is quoted more currency than the pool holds. The seller's call then reverts on the balance require, but the quote and `getPrice` are materially wrong while it is live.

**Proof**
- BootstrapPool.sol:71 — `phantomAmount = (_initialPrice * _bootstrapAmount) / 1e18;` (virtual, no tokens backing it).
- BootstrapPool.sol:134 — `_reserveCurrencyToken = phantomAmount + currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned;`
- BootstrapPool.sol:106 — `getAmountOut(_amountIn, address(agentToken))` prices against the inflated reserve.
- BootstrapPool.sol:110 — `require(currencyToken.balanceOf(address(this)) >= currencyTokenFeeEarned, "INSUFFICIENT_LIQUIDITY");` catches the shortfall only after the over-quote.

**Fix**
```diff
-        _reserveCurrencyToken = phantomAmount + currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned;
-        _reserveAgentToken = agentToken.balanceOf(address(this)) - agentTokenFeeEarned;
+        _reserveCurrencyToken = currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned;
+        _reserveAgentToken = agentToken.balanceOf(address(this)) - agentTokenFeeEarned;
```
<!--/F-->

<!--F key=BootstrapPool|getAmountIn|divisor-underflow conf=75 kind=FINDING agents=2-->
[75] **getAmountIn Divides by Zero When AmountOut Reaches Reserve**

`BootstrapPool.getAmountIn` · Confidence: 75

**Description**
`getAmountIn` checks only that `_reserveOut > 0` and `_amountOut > 0`. It never checks `_amountOut < _reserveOut`. When `_amountOut` equals or exceeds `_reserveOut`, line 171 computes `(_reserveOut - _amountOut)`, which underflows, or yields a zero denominator. The division then panics. A caller who asks for a full-size output gets a panic instead of a clean revert, and `maxSwapAmount` forwards this raw value.

**Proof**
- BootstrapPool.sol:169 — `require(_amountOut > 0 && _reserveIn > 0 && _reserveOut > 0);` (no upper bound on `_amountOut`).
- BootstrapPool.sol:171 — `uint256 _denominator = (_reserveOut - _amountOut) * fee;` (underflow or zero).
- BootstrapPool.sol:172 — `_amountIn = _numerator / _denominator;` (division by zero panics).
- BootstrapPool.sol:182-185 — `maxSwapAmount` passes `currencyToken.balanceOf(...) - currencyTokenFeeEarned` into `getAmountIn`, which can equal the reserve from the caller's view.

**Fix**
```diff
-        require(_amountOut > 0 && _reserveIn > 0 && _reserveOut > 0);
+        require(_amountOut > 0 && _reserveIn > 0 && _reserveOut > _amountOut);
```
<!--/F-->

<!--F key=BootstrapPool|buy|fee-accounting-rounding-drain conf=75 kind=FINDING agents=6-->
[75] **Dust Buys Credit Fee Counter Past Real Balance and Block Sells**

`BootstrapPool.buy` · Confidence: 75

**Description**
`buy` credits `currencyTokenFeeEarned += _amountIn - (_amountIn * fee) / 10_000` (line 87). With `fee = 9900`, a buy of 1 unit credits a fee of 1 while `getAmountOut` returns 0. `getReserves` subtracts the fee counter from the balance (line 134). A buyer repeats 1-unit buys to inflate the counter; the currency reserve stays frozen and the pool becomes mispriced. After enough buys the fee counter exceeds real balance, and honest sellers revert on line 110. Sell mirrors this on `agentTokenFeeEarned` (line 107). The buyer spends real currency per buy, so net profit is bounded, but compounding mispricing and blocked sellers are real.

**Proof**
- BootstrapPool.sol:87 — `currencyTokenFeeEarned += _amountIn - (_amountIn * fee) / 10_000;` (fee rounded up on gross, credited before transfer).
- BootstrapPool.sol:107 — `agentTokenFeeEarned += _amountIn - (_amountIn * fee) / 10_000;` (mirror on sell).
- BootstrapPool.sol:134 — `_reserveCurrencyToken = phantomAmount + currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned;`
- BootstrapPool.sol:110 — `require(currencyToken.balanceOf(address(this)) >= currencyTokenFeeEarned, "INSUFFICIENT_LIQUIDITY");` reverts once the counter overshoots balance.
- BootstrapPool.sol:68 — `fee = 10_000 - _fee;` so small `_fee` keeps the per-unit fee near 1.

**Fix**
```diff
-        currencyTokenFeeEarned += _amountIn - (_amountIn * fee) / 10_000;
+        // credit only the fee on the portion actually retained, floor to zero
+        uint256 _feeAmount = _amountIn - (_amountIn * fee) / 10_000;
+        currencyTokenFeeEarned += (_feeAmount == 0 || _amountIn < 1e4) ? 0 : _feeAmount;
```
<!--/F-->

<!--F key=BootstrapPool|maxSwapAmount|unaccounted-phantom-in-cap conf=50 kind=FINDING agents=4-->
[50] **maxSwapAmount Omits Phantom Amount From Output Reserve**

`BootstrapPool.maxSwapAmount` · Confidence: 50

**Description**
`maxSwapAmount(agentToken)` calls `getAmountIn(currencyToken.balanceOf(this) - currencyTokenFeeEarned, currencyToken)`. The sell path prices against `phantomAmount + balance - feeEarned` (line 134), but the cap omits `phantomAmount`. The cap and the actual reserve disagree. When the fee counter overshoots the balance, the subtraction at line 183 also underflows. No caller in source uses this view to bound a real swap, so no loss is shown.

**Proof**
- BootstrapPool.sol:182-185 — `_amountIn = getAmountIn(currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned, address(currencyToken));`
- BootstrapPool.sol:134 — `_reserveCurrencyToken = phantomAmount + currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned;` (includes phantom, cap does not).
- BootstrapPool.sol:171 — `(_reserveOut - _amountOut)` underflows when the cap equals or exceeds the reserve.

**Fix**
```diff
-            _amountIn = getAmountIn(
-                currencyToken.balanceOf(address(this)) - currencyTokenFeeEarned,
-                address(currencyToken)
-            );
+            (uint256 _reserveCurrency, uint256 _reserveAgent) = getReserves();
+            _amountIn = getAmountIn(_reserveCurrency, address(currencyToken));
```
<!--/F-->

## LEADS


<!--F key=BootstrapPool|moveLiquidity|misattributed-to-liquiditymanager kind=LEAD agents=1-->

- **moveLiquidity has no caller check (record filed under the wrong contract)** — `BootstrapPool.moveLiquidity` — the raw record's own `group_key` is `LiquidityManager|moveLiquidity|unguarded-caller`; the same mechanism is itemised under LiquidityManager. `LiquidityManager.moveLiquidity()` has no caller check and no `initialized` guard; an outside caller who learns the manager address can move residual balances to the Agent. UNVERIFIED: how an attacker learns the address in production — `agentManager` is not public on `AgentFactory`.

<!--/F-->

<!--F key=BootstrapPool|addLiquidityToFraxswap|misattributed-to-liquiditymanager kind=LEAD agents=1-->

- **mini-mint truncation (record filed under the wrong contract)** — `BootstrapPool.addLiquidityToFraxswap` — the raw record's own `group_key` is `LiquidityManager|addLiquidityToFraxswap|mini-mint-rounding`; the same mechanism is itemised under LiquidityManager. `liquidityAmount / 1_000_000` and `currencyAmount / 1_000_000` truncate to zero below 1e6, then the swap loop reads zero reserves. UNVERIFIED: the minimum initial liquidity that reaches this path.

<!--/F-->
<!--F key=BootstrapPool|kill|fee-sweep-reverts-after-rounding kind=LEAD agents=1-->
**Fee Sweep Reverts After Dust Buy Inflation**

`BootstrapPool.kill`

**Code smells**
- `_sweepFees` transfers `currencyTokenFeeEarned` with no cap against real balance (line 197).
- Same rounding that inflates the counter in `buy` (line 87).
- `kill` calls `_sweepFees` first (line 117), so a SafeERC20 revert blocks kill.

**Unverified**
Whether the counter can exceed real balance in a funded pool without the attacker first paying more currency than a sweep would return.
<!--/F-->

<!--F key=BootstrapPool|buy|recipient-parameter-forwards kind=LEAD agents=1-->
**Buy and Sell Forward to Arbitrary Recipient**

`BootstrapPool.buy`

**Code smells**
- `buy(uint256,address)` and `sell(uint256,address)` have no recipient bound (lines 85, 105).

**Unverified**
No defect; recipient gifting is intended. Kept as a note only.
<!--/F-->

<!--F key=BootstrapPool|getAmountIn|wrong-reserve-direction kind=LEAD agents=1-->
**Reserve Direction in getAmountIn Only a Naming Issue**

`BootstrapPool.getAmountIn`

**Code smells**
- Line 167 `(_reserveOut, _reserveIn) = getReserves();` for the currency-token branch.
- Assignment order is internally consistent.

**Unverified**
No directional defect found; only naming is unclear.
<!--/F-->

<!--F key=BootstrapPool|phantomAmount|precision-loss kind=LEAD agents=1-->
**Phantom Amount Truncates From Initial Price**

`BootstrapPool.phantomAmount`

**Code smells**
- Line 71 `phantomAmount = (_initialPrice * _bootstrapAmount) / 1e18;` rounds down below 1e18.

**Unverified**
Magnitude of the price shortfall for real initial-price values.
<!--/F-->


<!--F key=BootstrapPool|buy|fee-on-transfer-mismatch kind=LEAD agents=1-->
**Fee-on-Transfer Currency Breaks Reserve Accounting**

`BootstrapPool.buy`

**Code smells**
- `buy`/`sell` trust `_amountIn`, not the received balance (lines 87-88, 107-108).

**Unverified**
Requires a fee-on-transfer currency token, which the owner sets; behavior of such a token not exercised.
<!--/F-->

<!--F key=BootstrapPool|sweepFees|callable-by-anyone kind=LEAD agents=1-->
**sweepFees Callable by Any Address**

`BootstrapPool.sweepFees`

**Code smells**
- `sweepFees()` (line 190) and `_sweepFees` (line 195) have no caller check.
- `_sweepFees` reads `LiquidityManager(owner).owner()` and transfers a zero balance freely.

**Unverified**
No value loss from unsolicited calls; recipient tolerance unproven.
<!--/F-->

<!--F key=BootstrapPool|sell|fee-accounting-inflation kind=LEAD agents=1-->
**Sell Fee Counter Lowers Agent Reserve**

`BootstrapPool.sell`

**Code smells**
- Line 107 credits `agentTokenFeeEarned` on gross input.
- Line 135 subtracts it from the agent reserve.

**Unverified**
No profitable drain sequence found.
<!--/F-->

<!--F key=BootstrapPool|getReserves|reserve-drift-sandwich kind=LEAD agents=1-->
**Cumulative Fee Counters Move Reported Price**

`BootstrapPool.getReserves`

**Code smells**
- Fee counters rise every swap and reset only in `_sweepFees`.
- Reserves subtract them, so price drifts with volume (lines 134-135).

**Unverified**
No profitable trading sequence constructed.
<!--/F-->

<!--F key=BootstrapPool|kill|permissionless-liquidity-move kind=LEAD agents=1-->
**Anyone Can Time the Liquidity Move**

`BootstrapPool.kill`

**Code smells**
- `LiquidityManager.moveLiquidity` (line 1195 in raw) is permissionless and calls `kill()`.

**Unverified**
No value loss from the timing found.
<!--/F-->

<!--F key=BootstrapPool|kill|direct-owner-manager-mismatch kind=LEAD agents=1-->
**Directly Deployed Pool Reads Manager Owner and Reverts**

`BootstrapPool.kill`

**Code smells**
- `owner = msg.sender` in constructor (line 67).
- `_sweepFees` calls `LiquidityManager(owner).owner()` (line 196), which reverts for a non-manager owner.

**Unverified**
No caller profits from the block; expected factory deployment.
<!--/F-->


<!--F key=BootstrapPool|getPrice|phantom-inclusion-in-migration-price kind=LEAD agents=1-->
**Migration Price Includes Phantom Amount**

`BootstrapPool.getPrice`

**Code smells**
- `getPrice` divides `(phantomAmount + realCurrency)` by agent reserve (lines 126-127).
- `moveLiquidity` adds only real currency as liquidity.

**Unverified**
Mispricing exploit beyond initial arbitrage not proven.
<!--/F-->

## COMPLETENESS
Completeness: 13 unique (Contract, function) in raw, 13 covered in final.
