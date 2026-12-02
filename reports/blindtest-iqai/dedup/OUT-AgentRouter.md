## DESTINATIONS
RECORD 1 | - | REJECT | /tmp/p4/src/src/BootstrapPool.sol:142 `function getAmountOut(uint256 _amountIn, address _tokenIn) public view notKilled returns (uint256 _amountOut) {` | AgentRouter.sol:147 calls BootstrapPool.getAmountOut, whose `notKilled` modifier reverts whenever the pool is killed, so the killed-pool Fraxswap branch at AgentRouter.sol:148-152 is always taken and the underflow/require failure never occurs.
RECORD 2 | AgentRouter|buy|min-out-check-after-swap | MERGED
RECORD 3 | AgentRouter|buy|wrong-token-in-swap-quote | LEAD
RECORD 4 | AgentRouter|sell|wrong-token-in-swap-quote | LEAD
RECORD 5 | AgentRouter|buy|min-out-check-after-swap | MERGED
RECORD 6 | AgentRouter|buy|front-run-sync | LEAD
RECORD 7 | AgentRouter|buy|min-out-check-after-swap | MERGED
RECORD 8 | AgentRouter|buy|stale-twamm-reserve-pricing | LEAD
RECORD 9 | AgentRouter|buy|fraxswap-swap-no-k | LEAD
RECORD 10 | AgentRouter|buy|min-out-check-after-swap | MERGED
RECORD 11 | AgentRouter|buy|missing-approval-reset | LEAD

## FINDINGS

<!--F key=AgentRouter|buy|min-out-check-after-swap conf=80 kind=FINDING agents=4-->
[80] **buy verifies minimum output only after the swap moves funds**

`AgentRouter.buy` · Confidence: 80

**Description**
The five-argument `buy` runs the swap first and compares `_amountOut` to `_minAmountOut` last, at line 88. On the bootstrap branch the pool has already pulled the caller's currency and paid out agent tokens; on the Fraxswap branch the pair has already transferred the output (records 2, 5, 7, 10). Because the comparison runs after the swap, `_minAmountOut` cannot stop a sandwich before the swap price is fixed; the caller pays gas for a revert and gets no protection from the router's own guard. A revert undoes all state, so no funds are lost in isolation; the material effect is a broken slippage guard that wastes gas and gives a sandwiched victim no pre-trade protection.

**Proof**
- AgentRouter.sol:75 `            _amountOut = bootstrapPool.buy(_amountIn, _recipient);` — output already paid.
- AgentRouter.sol:83 `                fraxswapPair.swap(0, _amountOut, _recipient, "");` — output already transferred.
- AgentRouter.sol:88 `        if (_amountOut < _minAmountOut) revert InsufficientAmountOut();` — check runs after both branches.

**Fix**
```diff
-            _amountOut = bootstrapPool.buy(_amountIn, _recipient);
+            _amountOut = bootstrapPool.getAmountOut(_amountIn, address(currencyToken));
+            if (_amountOut < _minAmountOut) revert InsufficientAmountOut();
+            _amountOut = bootstrapPool.buy(_amountIn, _recipient);
```
```diff
-        if (_amountOut < _minAmountOut) revert InsufficientAmountOut();
+        // apply the same pre-swap check on the Fraxswap branch right after getAmountOut (line 80)
+        if (_amountOut < _minAmountOut) revert InsufficientAmountOut(); // moved before swap
```
<!--/F-->

## LEADS

<!--F key=AgentRouter|buy|wrong-token-in-swap-quote kind=LEAD agents=1-->
**suspected wrong tokenIn in killed-pool buy quote**
`AgentRouter.buy`

**Code smells**
- In the killed branch, `buy` calls `fraxswapPair.getAmountOut(_amountIn, address(currencyToken))` at AgentRouter.sol:80 and then branches the output slot on `token0()` at line 82-86.
- The reported defect assumes `token0 == currencyToken` always. This does not hold: FraxswapFactory sorts `tokenA < tokenB` by address (FraxswapFactory.sol:54), so token0 is the lower address, not necessarily the currency token. The router does check `token0()` and selects the output slot correctly for both orderings.

**Unverified**
The premise that the quote passes the wrong `tokenIn` is contradicted by the router's own `token0()` branch. No path was found where `buy` pays the wrong asset; keep as a lead only if a concrete pair where the branch mis-selects is found.
<!--/F-->

<!--F key=AgentRouter|sell|wrong-token-in-swap-quote kind=LEAD agents=1-->
**suspected wrong output asset in killed-pool sell**
`AgentRouter.sell`

**Code smells**
- In the killed branch, `sell` quotes `getAmountOut(_amountIn, _agentToken)` at AgentRouter.sol:121 and branches the output slot on `token0() == _agentToken` at line 123-127.
- `sell` spends the agent token (correct `tokenIn`) and pays the currency token; when `token0 == _agentToken` it uses `swap(0, _amountOut)` (currency is token1) and otherwise `swap(_amountOut, 0)` (currency is token0). Both map correctly to the pair's address-sorted token order.

**Unverified**
The claimed wrong-asset payment is not reachable under address-sorted token ordering. The `sync()`+`getAmountOut`+`swap` sequence could revert on the K check if reserves move between sync and swap, but that needs a mechanism (reentrancy or same-block trade) not shown; keep as a lead.
<!--/F-->

<!--F key=AgentRouter|buy|front-run-sync kind=LEAD agents=1-->
**sync before quote lets a third party set the reserves**
`AgentRouter.buy`

**Code smells**
- `fraxswapPair.sync()` at AgentRouter.sol:79 and :120 records reserves from whatever balances the pair holds at call time. A third party can transfer tokens or trade before the victim transaction and choose the reserves `getAmountOut` reads.
- Profit after fees is not proven.

**Unverified**
Whether an attacker can extract value, net of the pair fee, by front-running the `sync` reserve snapshot; no profit math was shown.
<!--/F-->

<!--F key=AgentRouter|buy|stale-twamm-reserve-pricing kind=LEAD agents=1-->
**sync reserves may differ from TWAMM-adjusted reserves**
`AgentRouter.buy`

**Code smells**
- `sync()` runs `execVirtualOrders`, which can move reserves; if `newSwapsPaused` is set or the TWAMM order is not up to date, the price `getAmountOut` reads may not match the price `swap` re-checks.

**Unverified**
Whether a TWAMM state exists that makes the quote and the swap disagree and causes a material mis-price rather than a revert.
<!--/F-->

<!--F key=AgentRouter|buy|fraxswap-swap-no-k kind=LEAD agents=1-->
**unchecked getPair result**
`AgentRouter.buy`

**Code smells**
- `fraxswapFactory.getPair(...)` at AgentRouter.sol:78 and :119 is used without a zero-address check; a missing pair makes the calls revert on address(0).

**Unverified**
No path was found that creates an agent token with no Fraxswap pair after kill, so this is a robustness smell, not a proven loss.
<!--/F-->

<!--F key=AgentRouter|buy|missing-approval-reset kind=LEAD agents=1-->
**buy leaves a live allowance to the bootstrap pool**
`AgentRouter.buy`

**Code smells**
- `currencyToken.forceApprove(address(bootstrapPool), _amountIn)` at AgentRouter.sol:74 remains after `buy` returns.

**Unverified**
No function in BootstrapPool was found that spends this allowance without a matching transfer, so the leftover allowance is not exploitable as-is.
<!--/F-->

## COMPLETENESS
Completeness: 3 unique (Contract, function) in raw, 3 covered in final.
