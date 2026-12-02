## DESTINATIONS
RECORD 1 | LiquidityManager|getMaxSell|wrong-formula | MERGED
RECORD 2 | LiquidityManager|getMaxSell|wrong-formula | MERGED
RECORD 3 | LiquidityManager|getMaxSell|wrong-formula | MERGED
RECORD 4 | LiquidityManager|initializeBootstrapPool|unguarded-initializer | MERGED
RECORD 5 | LiquidityManager|moveLiquidity|price-manipulation | MERGED
RECORD 6 | LiquidityManager|moveLiquidity|unbounded-share-transfer | MERGED
RECORD 7 | LiquidityManager|addLiquidityToFraxswap|pre-existing-pair-drain | MERGED
RECORD 8 | LiquidityManager|getMaxSell|wrong-formula | MERGED
RECORD 9 | LiquidityManager|moveLiquidity|slippage-bypass | MERGED
RECORD 10 | LiquidityManager|moveLiquidity|price-manipulation | MERGED
RECORD 11 | LiquidityManager|addLiquidityToFraxswap|loss-on-swap | MERGED
RECORD 12 | LiquidityManager|addLiquidityToFraxswap|swap-amount-inconsistent | MERGED
RECORD 13 | LiquidityManager|moveLiquidity|gate-skipped-zero-target | MERGED
RECORD 14 | LiquidityManager|initializeBootstrapPool|unguarded-initializer | MERGED
RECORD 15 | LiquidityManager|getMaxSell|wrong-formula | MERGED
RECORD 16 | LiquidityManager|addLiquidityToFraxswap|mint-directed-to-pair-address | MERGED

## FINDINGS

<!--F key=LiquidityManager|getMaxSell|wrong-formula conf=90 kind=FINDING agents=5-->
[90] **getMaxSell Formula Returns Zero and Never Rebalances the Swap**

`LiquidityManager.getMaxSell` · Confidence: 90

**Description**
The getMaxSell helper must return how much input token to sell so the pair ratio matches the desired ratio. For the common case where the currency reserve is larger than the agent reserve (reserveOut + tokenOut relative to minus), the intermediate `prod` is smaller than `minus`, so the function returns `maxSell = 0` without reverting. Caller `addLiquidityToFraxswap` then skips the swap round (guarded by `if (amountIn > 0)`), so no agent-token-to-currency rebalance happens. The migration mints LP at an unbalanced ratio; the agent governance receives LP whose implied price differs from the intended ratio, and value is left in the pair for anyone who arbitrages it. A second mechanism is math precision: `Math.sqrt` floors twice and the product of two floored roots compounds the error, so even when non-zero the result is biased low. A third mechanism is uint overflow: `Math.sqrt(reserveOut*reserveIn) * Math.sqrt((reserveOut+tokenOut)*(reserveIn+tokenIn))` multiplies two values near 1e38 that can exceed uint256 for very large reserves, reverting migration.

**Proof**
- `LiquidityManager.sol:238` `uint256 prod = Math.sqrt(reserveOut * reserveIn) * Math.sqrt((reserveOut + tokenOut) * (reserveIn + tokenIn));`
- `LiquidityManager.sol:239` `uint256 minus = reserveIn * tokenOut + reserveOut * reserveIn;`
- `LiquidityManager.sol:240` `if (prod > minus) maxSell = (prod - minus) / (reserveOut + tokenOut);` — when `prod <= minus`, maxSell stays 0 (no revert).
- With reserveIn=40e18, reserveOut=160e18, tokenOut=0/…, prod≈1.131e22 < minus≈1.28e22 → maxSell=0.
- `LiquidityManager.sol:189-202` the agent→currency branch: `uint256 amountIn = getMaxSell(...); if (amountIn > 0) { ... }` — a zero result silently skips the swap.
- `LiquidityManager.sol:207-209` final mint uses the un-rebalanced `liquidityAmount`/`currencyAmount`.

**Fix**
```diff
- uint256 prod = Math.sqrt(reserveOut * reserveIn) * Math.sqrt((reserveOut + tokenOut) * (reserveIn + tokenIn));
- uint256 minus = reserveIn * tokenOut + reserveOut * reserveIn;
- if (prod > minus) maxSell = (prod - minus) / (reserveOut + tokenOut);
+ // Correct closed-form solution of (reserveOut-y)/(reserveIn+x) = (tokenOut+y)/(tokenIn-x)
+ // with y = x*reserveOut/reserveIn, computed without the floored-sqrt product:
+ uint256 num = Math.sqrt((reserveOut + tokenOut) * (reserveIn + tokenIn));
+ uint256 den = Math.sqrt(reserveOut * reserveIn);
+ if (num > den) maxSell = ((num - den) * reserveIn) / (reserveIn + reserveOut);
```
<!--/F-->

<!--F key=LiquidityManager|initializeBootstrapPool|unguarded-initializer conf=88 kind=FINDING agents=2-->
[88] **initializeBootstrapPool Has No Access Control**

`LiquidityManager.initializeBootstrapPool` · Confidence: 88

**Description**
`initializeBootstrapPool` is external with no modifier; it only checks the `initialized` flag. The factory `AgentFactory.createAgent` funds the manager with `initialLiquidity` and then calls `manager.initializeBootstrapPool()` (`AgentFactory.sol:118-119`). Any address can call it first on a freshly deployed manager: the attacker call executes `agentToken.safeTransfer(address(bootstrapPool), initialLiquidity)` against the current manager balance. The factory then calls it again and reverts on `require(!initialized)`, aborting `createAgent`. Because the manager address is not published before the factory call, the practical impact is a griefing revert of the create step, and after any later AIToken transfer to a manager the flag-gated second-seed path (`unguarded-double-seed`) is also reachable. The missing init guard is an access-gap amplifier.

**Proof**
- `LiquidityManager.sol:95-100`:
  `function initializeBootstrapPool() external {`
  `require(!initialized, "BootstrapPool already initialized");`
  `initialized = true;`
  `bootstrapPool = new BootstrapPool(...);`
  `agentToken.safeTransfer(address(bootstrapPool), initialLiquidity);`
  No `onlyFactory` / `onlyOwner` / `msg.sender` check.
- `AgentFactory.sol:118` `token.safeTransfer(address(manager), initialLiquidity);`
- `AgentFactory.sol:119` `manager.initializeBootstrapPool();` — reverts if an attacker set `initialized` first.

**Fix**
```diff
- function initializeBootstrapPool() external {
+ function initializeBootstrapPool() external {
+     require(msg.sender == owner, "only factory");
      require(!initialized, "BootstrapPool already initialized");
```
<!--/F-->

<!--F key=LiquidityManager|moveLiquidity|price-manipulation conf=80 kind=FINDING agents=3-->
[80] **moveLiquidity Is Permissionless and Prices Migration at Spot**

`LiquidityManager.moveLiquidity` · Confidence: 80

**Description**
`moveLiquidity` has no access control. Any caller can start the migration once `_reserveCurrencyToken >= targetCCYLiquidity` (or the factory target, and also when either target is zero, see gate-skipped-zero-target). The token amount is sized from the live spot price `bootstrapPool.getPrice()` (line 105/117). An attacker buys agent token in the BootstrapPool just before calling `moveLiquidity`, pushing the spot price; the derived `liquidityAmount = currencyAmount*1e18/price` shrinks, and the Fraxswap pair is seeded at the attacker-chosen ratio. The attacker then sells into the mispriced new pair for profit. Different mechanism also folded in: `_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity` with `targetCCYLiquidity == 0` makes the gate always true (`>= 0`), so migration runs at any reserve level, amplifying the manipulation.

**Proof**
- `LiquidityManager.sol:103` `function moveLiquidity() external {` — no modifier, no `msg.sender` check.
- `LiquidityManager.sol:105` `uint256 price = bootstrapPool.getPrice();`
- `BootstrapPool.sol:127` `_price = (_reserveCurrencyToken * 1e18) / _reserveAgentToken;` — spot price, moves on `buy`/`sell` (`BootstrapPool.sol:85-113`).
- `LiquidityManager.sol:117` `uint256 liquidityAmount = (currencyAmount * 1e18) / price;`
- `LiquidityManager.sol:109-112` `require(_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity, ...)` — with a zero target this is always true.

**Fix**
```diff
- function moveLiquidity() external {
+ function moveLiquidity() external {
+     require(msg.sender == owner || msg.sender == agent, "not authorized");
+     require(targetCCYLiquidity > 0 && AgentFactory(owner).targetCCYLiquidity() > 0, "zero target");
      require(!bootstrapPool.killed(), "BootstrapPool already killed");
-     uint256 price = bootstrapPool.getPrice();
+     uint256 price = bootstrapPool.getPrice(); // replace with a time-weighted price
```
<!--/F-->

<!--F key=LiquidityManager|moveLiquidity|unbounded-share-transfer conf=78 kind=FINDING agents=1-->
[78] **moveLiquidity Sends All Currency to Agent and Zero to Factory**

`LiquidityManager.moveLiquidity` · Confidence: 78

**Description**
The manager's owner is `AgentFactory` (`AgentFactory.sol:165`), and the BootstrapPool's `owner` is the manager, so `bootstrapPool.kill()` sweeps all pool balances to the manager. `moveLiquidity` then transfers the entire agent-token and currency-token balance to `agent` (lines 123-124). Nothing returns the currency to `AgentFactory`, the economic owner of the bootstrap fees (`BootstrapPool.currencyTokenFeeEarned`/`agentTokenFeeEarned`). For each migration the factory receives zero currency even though its fees accrued in the pool. Effect: the factory's fee revenue is redirected to the agent, a material loss to the factory owner.

**Proof**
- `AgentFactory.sol:165` `address(this)` as `_owner` → `LiquidityManager.owner = AgentFactory`.
- `BootstrapPool.sol:67` `owner = msg.sender;` (manager), `BootstrapPool.sol:117-120` `kill()` transfers both token balances to the manager.
- `LiquidityManager.sol:123` `agentToken.safeTransfer(address(agent), agentToken.balanceOf(address(this)));`
- `LiquidityManager.sol:124` `currencyToken.safeTransfer(address(agent), currencyToken.balanceOf(address(this)));` — no transfer to `owner` (AgentFactory).

**Fix**
```diff
- agentToken.safeTransfer(address(agent), agentToken.balanceOf(address(this)));
- currencyToken.safeTransfer(address(agent), currencyToken.balanceOf(address(this)));
+ agentToken.safeTransfer(address(agent), agentToken.balanceOf(address(this)));
+ currencyToken.safeTransfer(owner, currencyToken.balanceOf(address(this)));
```
<!--/F-->

<!--F key=LiquidityManager|addLiquidityToFraxswap|pre-existing-pair-drain conf=80 kind=FINDING agents=1-->
[80] **Pre-Existing Fraxswap Pair Lets Attacker Drain Bootstrap Liquidity**

`LiquidityManager.addLiquidityToFraxswap` · Confidence: 80

**Description**
The token address is public at creation (`AgentFactory.sol:94`), but the pair is only created at migration time (`LiquidityManager.sol:137-140`). An attacker calls `FraxswapFactory.createPair(currencyToken, token, fee)` and mints 1 wei of each token first. At migration `addLiquidityToFraxswap` takes the `else` branch, mini-mints `liquidityAmount/1e6`, then runs three `getMaxSell` swap rounds against the attacker-seeded ratio, then a final mint. Because the attacker set the pair ratio, the swap rounds trade the bootstrap currency and agent tokens into the attacker's LP position; the attacker later burns the LP and keeps the pushed-in currency. The agent receives LP priced at the attacker ratio, and the bootstrap liquidity leaks to a third party.

**Proof**
- `LiquidityManager.sol:137-140` `fraxswapPair = IFraxswapPair(fraxswapFactory.getPair(...)); if (fraxswapPair == IFraxswapPair(address(0))) { ... createPair ... }` — attacker pair makes this false, taking the `else` path.
- `LiquidityManager.sol:148-152` mini mint, then `LiquidityManager.sol:158` `for (uint256 i = 0; i < 3; ++i)` swaps use the attacker ratio from `fraxswapPair.getReserves()`.
- `LiquidityManager.sol:173/189` `getMaxSell(...)` with attacker-controlled reserves (see also getMaxSell returning 0).
- `LiquidityManager.sol:207-209` final mint against the manipulated pair.

**Fix**
```diff
- fraxswapPair = IFraxswapPair(fraxswapFactory.getPair(address(currencyToken), address(agentToken)));
- if (fraxswapPair == IFraxswapPair(address(0))) {
+ // Create the pair and seed it atomically; reject a pair already seeded by a third party.
+ fraxswapPair = IFraxswapPair(fraxswapFactory.createPair(address(currencyToken), address(agentToken), fee));
+ if (fraxswapPair.totalSupply() == 0) {
```
<!--/F-->

<!--F key=LiquidityManager|moveLiquidity|slippage-bypass conf=75 kind=FINDING agents=1-->
[75] **BAMM Mint Receives Fraxswap LP Amounts as Input**

`LiquidityManager.moveLiquidity` · Confidence: 75

**Description**
`addLiquidityToFraxswap` computes `amountToBamm = balanceOf * shareToBamm / 10_000` from Fraxswap LP-token balance, approves the BAMM for that LP amount, and calls `bamm.mint(agent, amountToBamm)`. The IBAMM interface declares `mint(address to, uint256 lpIn)`, i.e. input is LP tokens, so the unit matches when the real BAMM pulls LP from the manager. If the deployed BAMM instead expects underlying token amounts (or mints proportional to `x*y`), the seeded share is mis-sized, and a caller-controlled BAMM factory return could misroute the seeded LP. The unit and the BAMM's real mint semantics are not proven from this bundle; impact is bounded to the `shareToBamm` fraction.

**Proof**
- `LiquidityManager.sol:211` `uint256 amountToBamm = (fraxswapPair.balanceOf(address(this)) * AgentFactory(owner).shareToBamm()) / 10_000;`
- `LiquidityManager.sol:216-217` `fraxswapPair.approve(address(bamm), amountToBamm); bamm.mint(agent, amountToBamm);`
- `IBAMM.sol:9` `function mint(address to, uint256 lpIn) external returns (uint256 bammOut);`

**Fix**
```diff
- fraxswapPair.approve(address(bamm), amountToBamm);
- bamm.mint(agent, amountToBamm);
+ fraxswapPair.approve(address(bamm), amountToBamm);
+ require(bamm.mint(agent, amountToBamm) > 0, "bamm mint failed");
+ // verify the BAMM pulled exactly amountToBamm LP tokens before continuing
```
<!--/F-->

<!--F key=LiquidityManager|addLiquidityToFraxswap|swap-amount-inconsistent conf=75 kind=FINDING agents=1-->
[75] **Swap Loop Rounds Are Not Precise and Can Revert Final Mint**

`LiquidityManager.addLiquidityToFraxswap` · Confidence: 75

**Description**
The three-round loop updates `liquidityAmount`/`currencyAmount` in opposite directions in the two branches and then the final mint (`LiquidityManager.sol:207-209`) relies on the pair applying its own rounding and fee. The code comment admits "the swap amount calculation is not precisely correct". When the residual ratio after three rounds is off, the final `mint` can add less liquidity than transferred, leaving unpaired tokens in the pair (the code never issues a min-liquidity lock). The mechanism is bounded: the loss is the unpaired residual, not the full amount, and no exact reserve set that forces the revert was proven.

**Proof**
- `LiquidityManager.sol:183-184` `currencyAmount -= amountIn; liquidityAmount += amountOut;`
- `LiquidityManager.sol:199-200` `liquidityAmount -= amountIn; currencyAmount += amountOut;`
- `LiquidityManager.sol:157` comment "we need to get the price in the pair close to the price in the bootstrap pool before we add liquidity. We do this in three rounds, because the swap amount calculation is not precisely correct."
- `LiquidityManager.sol:207-209` final transfers + `fraxswapPair.mint(address(this));`

**Fix**
```diff
- agentToken.safeTransfer(address(fraxswapPair), liquidityAmount);
- currencyToken.safeTransfer(address(fraxswapPair), currencyAmount);
- fraxswapPair.mint(address(this));
+ // After the loop, compute the exact mintable ratio and refund the residual
+ uint256 minted = fraxswapPair.mint(address(this));
+ require(minted > 0, "no liquidity minted");
+ // refund any unpaired agent/currency tokens left in the pair to the agent
```
<!--/F-->

<!--F key=LiquidityManager|addLiquidityToFraxswap|mint-directed-to-pair-address conf=75 kind=FINDING agents=1-->
[75] **First Mint Leaves Unpaired Tokens Stuck in the Pair**

`LiquidityManager.addLiquidityToFraxswap` · Confidence: 75

**Description**
On the create-pair branch the code transfers `liquidityAmount` agent tokens and `currencyAmount` currency tokens directly to the pair, then calls `fraxswapPair.mint(address(this))`. The pair mints LP from its balance minus reserves; if `liquidityAmount = currencyAmount*1e18/price` does not match `currencyAmount` at the pair ratio, the excess of one side is not paired, stays with zero LP backing it, and is never withdrawn by anyone. The code also issues no minimum-liquidity lock on the first mint. Effect is bounded: the leaked residual tokens have no owner and cannot be recovered.

**Proof**
- `LiquidityManager.sol:141-143` `agentToken.safeTransfer(address(fraxswapPair), liquidityAmount); currencyToken.safeTransfer(address(fraxswapPair), currencyAmount); fraxswapPair.mint(address(this));`
- `LiquidityManager.sol:117` `uint256 liquidityAmount = (currencyAmount * 1e18) / price;` — may not equal the pair's implied ratio.

**Fix**
```diff
- agentToken.safeTransfer(address(fraxswapPair), liquidityAmount);
- currencyToken.safeTransfer(address(fraxswapPair), currencyAmount);
- fraxswapPair.mint(address(this));
+ // transfer the exact proportional amount and lock a minimum liquidity
+ (uint112 r0, uint112 r1,) = fraxswapPair.getReserves();
+ uint256 minted = fraxswapPair.mint(address(this));
+ require(minted > MINIMUM_LIQUIDITY, "insufficient liquidity");
```
<!--/F-->

<!--F key=LiquidityManager|addLiquidityToFraxswap|loss-on-swap conf=75 kind=FINDING agents=1-->
[75] **Mini-Mint Division Truncates to Zero for Small Pools**

`LiquidityManager.addLiquidityToFraxswap` · Confidence: 75

**Description**
On the pre-existing pair branch the code mini-mints `liquidityAmount / 1_000_000` and `currencyAmount / 1_000_000`. If either amount is below 1e6 the division truncates to zero, the subsequent `fraxswapPair.mint` reverts on insufficient liquidity, and the pool cannot migrate. `initialLiquidity` is `token.totalSupply() - DAO - agent` (`AgentFactory.sol:106`), so a small total supply makes this reachable. Griefing/minor-DoS: migration is blocked rather than profited.

**Proof**
- `LiquidityManager.sol:148-150` `agentToken.safeTransfer(address(fraxswapPair), liquidityAmount / 1_000_000); currencyToken.safeTransfer(address(fraxswapPair), currencyAmount / 1_000_000); fraxswapPair.mint(address(this));`
- `AgentFactory.sol:106` `uint256 initialLiquidity = token.totalSupply() - mintToDAOAmount - mintToAgentAmount;`

**Fix**
```diff
- agentToken.safeTransfer(address(fraxswapPair), liquidityAmount / 1_000_000);
- currencyToken.safeTransfer(address(fraxswapPair), currencyAmount / 1_000_000);
+ uint256 minAgent = liquidityAmount / 1_000_000;
+ uint256 minCurrency = currencyAmount / 1_000_000;
+ require(minAgent > 0 && minCurrency > 0, "amount too small to migrate");
+ agentToken.safeTransfer(address(fraxswapPair), minAgent);
+ currencyToken.safeTransfer(address(fraxswapPair), minCurrency);
```
<!--/F-->

## LEADS

<!--F key=LiquidityManager|moveLiquidity|gate-skipped-zero-target kind=LEAD agents=1-->
**Zero Liquidity Target Skips the Migration Gate**

`LiquidityManager.moveLiquidity`

**Code smells**
- `LiquidityManager.sol:109-112` accepts `_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity`; with either target at 0 it is always true, so migration runs at any reserve level.
- `AgentFactory.sol:112` passes `targetCCYLiquidity` from an owner-setter with no >0 check (`setTargetCCYLiquidity`).

**Unverified**
Only the owner can set a zero target via `AgentFactory.setTargetCCYLiquidity`, so this needs the admin to misconfigure. No unprivileged amplifier was proven beyond the price-manipulation finding; it amplifies that mechanism and is folded into `LiquidityManager|moveLiquidity|price-manipulation`.
<!--/F-->

<!--F key=LiquidityManager|getMaxSell|integer-division-precision kind=LEAD agents=1-->
**Double Floored Sqrt Compounds Rounding Error**

`LiquidityManager.getMaxSell`

**Code smells**
- `LiquidityManager.sol:238` `Math.sqrt(reserveOut*reserveIn) * Math.sqrt((reserveOut+tokenOut)*(reserveIn+tokenIn))` floors twice; relative error grows as the sqrt scale, biasing `maxSell` low.

**Unverified**
The exact magnitude is not proven; in the test scenario (square reserves) the error is zero. Folded into `LiquidityManager|getMaxSell|wrong-formula` as a secondary mechanism; no separate standalone impact beyond that finding.
<!--/F-->

## COMPLETENESS
Completeness: 5 unique (Contract, function) in raw, 5 covered in final.
