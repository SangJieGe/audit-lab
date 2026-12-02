<!--RUN pass=1 agents=12/12-->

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

<!--F key=AgentRouter|buy|wrong-token-in-swap-quote kind=LEAD agents=1-->

- **suspected wrong tokenIn in killed-pool buy quote** — `AgentRouter.buy` — In the killed branch, `buy` calls `fraxswapPair.getAmountOut(_amountIn, address(currencyToken))` at AgentRouter.sol:80 and then branches the output slot on `token0()` at line 82-86. The reported defect assumes `token0 == currencyToken` always. This does not hold: FraxswapFactory sorts `tokenA < tokenB` by address (FraxswapFactory.sol:54), so token0 is the lower address, not necessarily the currency token. The router does check `token0()` and selects the output slot correctly for both orderings.  UNVERIFIED:  The premise that the quote passes the wrong `tokenIn` is contradicted by the router's own `token0()` branch. No path was found where `buy` pays the wrong asset; keep as a lead only if a concrete pair where the branch mis-selects is found.

<!--/F-->

<!--F key=AgentRouter|sell|wrong-token-in-swap-quote kind=LEAD agents=1-->

- **suspected wrong output asset in killed-pool sell** — `AgentRouter.sell` — In the killed branch, `sell` quotes `getAmountOut(_amountIn, _agentToken)` at AgentRouter.sol:121 and branches the output slot on `token0() == _agentToken` at line 123-127. `sell` spends the agent token (correct `tokenIn`) and pays the currency token; when `token0 == _agentToken` it uses `swap(0, _amountOut)` (currency is token1) and otherwise `swap(_amountOut, 0)` (currency is token0). Both map correctly to the pair's address-sorted token order.  UNVERIFIED:  The claimed wrong-asset payment is not reachable under address-sorted token ordering. The `sync()`+`getAmountOut`+`swap` sequence could revert on the K check if reserves move between sync and swap, but that needs a mechanism (reentrancy or same-block trade) not shown; keep as a lead.

<!--/F-->

<!--F key=AgentRouter|buy|front-run-sync kind=LEAD agents=1-->

- **sync before quote lets a third party set the reserves** — `AgentRouter.buy` — `fraxswapPair.sync()` at AgentRouter.sol:79 and :120 records reserves from whatever balances the pair holds at call time. A third party can transfer tokens or trade before the victim transaction and choose the reserves `getAmountOut` reads. Profit after fees is not proven.  UNVERIFIED:  Whether an attacker can extract value, net of the pair fee, by front-running the `sync` reserve snapshot; no profit math was shown.

<!--/F-->

<!--F key=AgentRouter|buy|stale-twamm-reserve-pricing kind=LEAD agents=1-->

- **sync reserves may differ from TWAMM-adjusted reserves** — `AgentRouter.buy` — `sync()` runs `execVirtualOrders`, which can move reserves; if `newSwapsPaused` is set or the TWAMM order is not up to date, the price `getAmountOut` reads may not match the price `swap` re-checks.  UNVERIFIED:  Whether a TWAMM state exists that makes the quote and the swap disagree and causes a material mis-price rather than a revert.

<!--/F-->

<!--F key=AgentRouter|buy|fraxswap-swap-no-k kind=LEAD agents=1-->

- **unchecked getPair result** — `AgentRouter.buy` — `fraxswapFactory.getPair(...)` at AgentRouter.sol:78 and :119 is used without a zero-address check; a missing pair makes the calls revert on address(0).  UNVERIFIED:  No path was found that creates an agent token with no Fraxswap pair after kill, so this is a robustness smell, not a proven loss.

<!--/F-->

<!--F key=AgentRouter|buy|missing-approval-reset kind=LEAD agents=1-->

- **buy leaves a live allowance to the bootstrap pool** — `AgentRouter.buy` — `currencyToken.forceApprove(address(bootstrapPool), _amountIn)` at AgentRouter.sol:74 remains after `buy` returns.  UNVERIFIED:  No function in BootstrapPool was found that spends this allowance without a matching transfer, so the leftover allowance is not exploitable as-is.

<!--/F-->

<!--F key=AgentFactory|setAgentStage|silent-failure conf=80 kind=FINDING agents=4-->

[80] **Failed Stage Authorization Returns Success and Breaks Liquidity Migration**

`AgentFactory.setAgentStage` · Confidence: 80

**Description**
`setAgentStage` has no access modifier and no `else` branch. If the caller is not the owner and not the agent's manager requesting stage 1, the function returns successfully but writes nothing. The intended migration path is affected. `LiquidityManager.moveLiquidity` calls `setAgentStage(agent, 1)` on line 127 with `msg.sender` equal to the manager instance, so the second condition needs `msg.sender == owner()`. The manager checks `AgentFactory(owner).targetCCYLiquidity()` on line 108. If the factory owner is not the manager, this comparison reverts before `kill`, so the migration never completes and the agent never reaches stage 1. If the owner is the manager, the owner branch is taken. The same silent-success path also lets any external caller call `setAgentStage` with arbitrary values and get a success result that changed nothing, so off-chain watchers cannot detect a rejected stage write.

**Proof**
`AgentFactory.sol:346-349`:
```
function setAgentStage(address _agent, uint256 _stage) external {
    if (msg.sender == owner() || (msg.sender == agentManager[_agent] && _stage == 1)) {
        Agent(payable(_agent)).setStage(_stage);
    }
}
```
`LiquidityManager.sol:108`: `uint256 factoryTargetCCYLiquidity = AgentFactory(owner).targetCCYLiquidity();`
`LiquidityManager.sol:127`: `AgentFactory(owner).setAgentStage(agent, 1);`
`Agent.sol:105-106`: `function setStage(uint256 _stage) public onlyFactory { if (_stage > stage) stage = _stage;`

**Fix**
```diff
-function setAgentStage(address _agent, uint256 _stage) external {
-    if (msg.sender == owner() || (msg.sender == agentManager[_agent] && _stage == 1)) {
-        Agent(payable(_agent)).setStage(_stage);
-    }
-}
+function setAgentStage(address _agent, uint256 _stage) external {
+    if (msg.sender == owner() || (msg.sender == agentManager[_agent] && _stage == 1)) {
+        Agent(payable(_agent)).setStage(_stage);
+    } else {
+        revert NotAuthorized();
+    }
+}
```

<!--/F-->

<!--F key=AgentFactory|createAgent|pool-parameter-init conf=75 kind=FINDING agents=1-->

[75] **Unset Liquidity Target Skips Pool Price and Supply Scaling**

`AgentFactory.createAgent` · Confidence: 75

**Description**
`initialPrice` and `targetCCYLiquidity` are storage variables with no initializer (default 0). `createAgent` forwards them unchanged to the `LiquidityManager` and then to the `BootstrapPool` (lines 111-112). The bootstrap price is derived from `initialPrice`, so a zero default launches the pool at a zero/undefined price. `targetCCYLiquidity` defaults to 0, so the end-criterion in `moveLiquidity` is always satisfied. Any caller can then call `moveLiquidity` after launch and force migration at the bootstrap price with whatever currency balance exists, including 0. Bounded settings to `setInitialPrice` and `setTargetCCYLiquidity` guard the values, but the default state is unsafe. The intended `1e18` scaling of `initialPrice` is also not enforced.

**Proof**
`AgentFactory.sol:39-41`:
```
uint256 public initialPrice;
// The target CCY liquidity
uint256 public targetCCYLiquidity;
```
`AgentFactory.sol:111-112`: `initialPrice,` / `targetCCYLiquidity,`
No constructor assignment in `AgentFactory.sol:68-71`.

**Fix**
```diff
     uint256 public initialPrice;
     // The target CCY liquidity
     uint256 public targetCCYLiquidity;
+    uint256 public constant PRICE_SCALE = 1e18;
```
Add guards before deployment in `createAgent`:
```diff
+        if (initialPrice == 0 || targetCCYLiquidity == 0) revert InvalidPoolConfig();
         LiquidityManager manager = deployLiquidityManager(
```

<!--/F-->

<!--F key=AgentFactory|createAgent|deploy-readiness kind=LEAD agents=3-->

- **Empty Bytecode and Reused CREATE2 Salt Block Agent Creation** — `AgentFactory.createAgent` — `agentBytecode`, `governorBytecode` and `liquidityManagerBytecode` default to empty. `create2` of empty bytecode returns an address with no code, and `if iszero(extcodesize(_manager)) revert(0,0)` (`AgentFactory.sol:175`) reverts every `createAgent` until the owner sets all three. `deployAgent`, `deployGovernor` and `deployLiquidityManager` all use `uint256 salt = agents.length` (`AgentFactory.sol:159,188,208`). A retry at the same index with identical constructor arguments collides, and `agents.push` runs after all deploys.  UNVERIFIED:  Whether the owner's deployment step always precedes first use, and whether an unprivileged actor can force a colliding index.

<!--/F-->

<!--F key=AgentFactory|setAgentStage|event-mismatch kind=LEAD agents=1-->

- **Stage Event Fires for Unchanged Stage** — `AgentFactory.setAgentStage` — `Agent.setStage` runs `if (_stage > stage) stage = _stage;` but always emits `StageSet(_stage)` (`Agent.sol:105-107`). The event can report a stage that was not stored.  UNVERIFIED:  No fund-loss path found; event consumers may misread the stage.

<!--/F-->

<!--F key=AgentFactory|createAgent|share-rounding kind=LEAD agents=2-->

- **DAO and Agent Share Rounding and DAO Self-Custody** — `AgentFactory.createAgent` — `mintToDAOAmount` and `mintToAgentAmount` use integer division (`AgentFactory.sol:104-106`); remainders fold into `initialLiquidity`, so totals stay consistent. The DAO share transfers to `address(this)` (the factory) (`AgentFactory.sol:116`), not to a DAO address. Only `recoverERC20` can move it.  UNVERIFIED:  Intended DAO recipient and whether the self-custody is by design.

<!--/F-->

<!--F key=AgentFactory|createAgent|transfer-to-governor kind=LEAD agents=2-->

- **Agent NFT Transfer to Governor Can Revert or Traverse Proxy** — `AgentFactory.createAgent` — `agent.transferFrom(address(this), address(governance), 0)` (`AgentFactory.sol:101`) needs the governor to accept the ERC721. Without a receiver it reverts and blocks `createAgent`. `Agent` inherits `Proxy`, so this call may resolve to `Proxy.fallback` -> `factory.defaultProxyImplementation()` when a default is set.  UNVERIFIED:  Whether the deployed governor bytecode includes an ERC721 receiver, and which proxy implementation the factory deploys by default.

<!--/F-->

<!--F key=AgentFactory|createAgent|fee-on-transfer kind=LEAD agents=2-->

- **Fee-on-Transfer Currency Underfunds Fee and Buy** — `AgentFactory.createAgent` — `currencyToken.transferFrom(msg.sender, address(this), creationFee)` (`AgentFactory.sol:89`) does not check the received amount. `currencyToken.safeTransferFrom(msg.sender, address(this), _amountToBuy)` then `approve`s `_amountToBuy` to the pool (`AgentFactory.sol:123-124`); a fee-on-transfer currency leaves the balance short and the `buy` reverts or mis-accounts.  UNVERIFIED:  Whether the deployed `currencyToken` charges a transfer fee.

<!--/F-->

<!--F key=AgentFactory|recoverERC20|rescue-of-agent-reserves kind=LEAD agents=1-->

- **Owner Can Rescue Factory-Held DAO Tokens** — `AgentFactory.recoverERC20` — `recoverERC20` transfers any token, including a live `AIToken`, from the factory to `owner()` (`AgentFactory.sol:357-359`). `createAgent` leaves `mintToDAOAmount` of each token on the factory (`AgentFactory.sol:116`), which the owner can move.  UNVERIFIED:  Owner-only; no unprivileged amplifier found. Potential loss if the owner acts against intent.

<!--/F-->

<!--F key=AgentFactory|moveLiquidity-end-criterion|zero-threshold kind=LEAD agents=1-->

- **Zero Factory Target Makes End-Criterion Always True** — `AgentFactory.moveLiquidity-end-criterion` — `AgentFactory.targetCCYLiquidity` defaults to 0 (`AgentFactory.sol:41`). In `LiquidityManager.moveLiquidity` the check `_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity` (`LiquidityManager.sol:109-112`) passes when the factory target is 0. Any caller can then kill the pool right after deploy and migrate at 0 currency.  UNVERIFIED:  Lives in `LiquidityManager`; `bootstrapPool.kill()` is `onlyOwner` where owner is the manager (not the external caller), so the immediate third-party kill trace does not hold. Only the zero-threshold default is confirmed in the factory.

<!--/F-->

<!--F key=Agent|setStage|stage-unlock conf=75 kind=FINDING agents=3-->

[75] **Anyone Moves Agent To Stage 1 Through Unguarded moveLiquidity**

`Agent.setStage` · Confidence: 75

**Description**
`LiquidityManager.moveLiquidity` has no access control and calls `AgentFactory.setAgentStage(agent, 1)`. The factory accepts that call because `msg.sender == agentManager[_agent]`. Any external account triggers `moveLiquidity`, so any external account unlocks stage 1. This opens `setTokenURI` and `setProxyImplementation`, lets TokenGovernor proposals pass (`proposalThreshold` returns 0 once stage is 1), and ends the bootstrap phase before holders choose. The stage value never decreases (`if (_stage > stage)`), so the early unlock is permanent.

**Proof**
`Agent.sol:105-106` — `function setStage(uint256 _stage) public onlyFactory { if (_stage > stage) stage = _stage; }`
`LiquidityManager.sol:103` — `function moveLiquidity() external {` (no modifier, no require on msg.sender)
`LiquidityManager.sol:110` — `_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity`
`AgentFactory.sol:112` — the manager is deployed with `targetCCYLiquidity`, while `AgentFactory.targetCCYLiquidity` (AgentFactory.sol:41) is unset (0) by default; a 0 factory target makes the second OR-clause always true and the end-criterion passes at any reserve.
`LiquidityManager.sol:127` — `AgentFactory(owner).setAgentStage(agent, 1);`
`AgentFactory.sol:347-348` — `if (msg.sender == owner() || (msg.sender == agentManager[_agent] && _stage == 1)) { Agent(payable(_agent)).setStage(_stage); }` and `AgentFactory.sol:179` — `agentManager[_agent] = address(_manager);`
`TokenGovernor.sol:75` — `if (agent.stage() == 0) return type(uint256).max;`

**Fix**
```diff
- function moveLiquidity() external {
+ function moveLiquidity() external {
+     require(msg.sender == owner || msg.sender == agent, "not authorized");
```
Option B (required-revert + non-zero target):
```diff
- if (msg.sender == owner() || (msg.sender == agentManager[_agent] && _stage == 1)) {
+ require(msg.sender == owner() || (msg.sender == agentManager[_agent] && _stage == 1), "not authorized");
```
```diff
- require(
-     _reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity,
+ require(
+     factoryTargetCCYLiquidity != 0 &&
+     (_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity),
```

<!--/F-->

<!--F key=Agent|setTokenURI|uri-lock conf=70 kind=FINDING agents=1-->

[70] **Owner Cannot Update URI Until A Stranger Moves Liquidity**

`Agent.setTokenURI` · Confidence: 70

**Description**
After `createAgent`, `token.transferOwnership` and `transferFrom` make the TokenGovernor the owner of the agent (AgentFactory.sol:100-101). The owner can call `setTokenURI`, but the `onlyWhenAlive` modifier reverts while `stage == 0`. Only a caller of `moveLiquidity` raises the stage. So a third party decides when the governance can correct the NFT listing URI. If the bootstrap target is never reached, the owner cannot change the URI at all.

**Proof**
`Agent.sol:41-42` — `modifier onlyWhenAlive() { if (stage == 0) revert NotAlive(); _; }`
`Agent.sol:113` — `function setTokenURI(uint256 tokenId, string memory _tokenURI) public onlyOwner onlyWhenAlive {`
`Agent.sol:33` — `uint256 public stage = 0;`
`Agent.sol:106` — `if (_stage > stage) stage = _stage;` (stage rises only through the factory)
`LiquidityManager.sol:127` — `AgentFactory(owner).setAgentStage(agent, 1);` (the only effect path, unguarded)

**Fix**
```diff
- function setTokenURI(uint256 tokenId, string memory _tokenURI) public onlyOwner onlyWhenAlive {
+ function setTokenURI(uint256 tokenId, string memory _tokenURI) public onlyOwner {
```

<!--/F-->

<!--F key=Agent|initializeToken|missing-zero-address-check kind=LEAD agents=1-->

- **initializeToken Accepts Zero Address** — `Agent.initializeToken` — `if (token == AIToken(address(0))) token = _token;` has no `_token != address(0)` require (Agent.sol:79). Only the factory calls it during `createAgent` with a freshly deployed AIToken (AgentFactory.sol:94-95).  UNVERIFIED:  No external caller reaches `initializeToken` with a zero address; the token is also immutable in practice because a later call is a no-op.

<!--/F-->

<!--F key=Agent|_implementation|proxy-selector-collision kind=LEAD agents=2-->

- **Fallback Delegates To Factory-Controlled Default Implementation** — `Agent._implementation` — `_implementation()` returns `factory.defaultProxyImplementation()` when `proxyImplementation == 0` (Agent.sol:85-89). `setDefaultProxyImplementation` has `onlyOwner` and no `allowedProxyImplementation` whitelist check (AgentFactory.sol:328-331), unlike `setProxyImplementation` (Agent.sol:96). Any selector not implemented locally is delegatecalled into that address in the agent's storage context.  UNVERIFIED:  Only the factory owner can change the default, so harm needs an admin to act maliciously or against intent; no concrete unprivileged amplifier or drain path was found that interrupts before harm.

<!--/F-->

<!--F key=AIToken|mint|owner-mint-no-supply-cap conf=80 kind=FINDING agents=4-->

[80] **Uncapped owner mint lets governor dilute holders**

`AIToken.mint` · Confidence: 80

**Description**
`mint` is guarded only by `onlyOwner` and has no maximum supply. Ownership starts at the `Agent` and moves to the `TokenGovernor` when `createAgent` calls `agent.transferOwnership(governance)`. The governor must first pass a proposal, and that proposal needs the 25% quorum from `GovernorVotesQuorumFraction(4)`. When the proposal executes, the governor mints any amount to any address, so holders who do not vote lose relative voting power. The same limit also inflates the circulating supply that later quorum is measured against. This is a bounded, admin-gated governance risk with no unprivileged amplifier.

**Proof**
- `AIToken.sol:56` `function mint(address to, uint256 amount) external onlyOwner {`
- `AIToken.sol:57` `_mint(to, amount);` — no cap or `require` on supply.
- `AgentFactory.sol:100` `agent.transferOwnership(address(governance));`
- `Agent.sol:27` `AIToken public token;` and `AgentFactory.sol:94` `AIToken token = new AIToken(string.concat(_name, " by IQ"), _symbol, address(agent), address(this));` — the `Agent` is the initial owner of the token.
- `TokenGovernor.sol:55` `GovernorVotesQuorumFraction(4)` — a proposal needs 25% quorum before `mint` can execute.

**Fix**
```diff
-     function mint(address to, uint256 amount) external onlyOwner {
-         _mint(to, amount);
+     uint256 public constant MAX_SUPPLY = 1_000_000_000 * 10 ** 18;
+     function mint(address to, uint256 amount) external onlyOwner {
+         require(totalSupply() + amount <= MAX_SUPPLY, "supply cap");
+         _mint(to, amount);
```

<!--/F-->

<!--F key=AIToken|constructor|decimal-mismatch kind=LEAD agents=1-->

- **- **Claimed decimal mismatch in INITAL_SUPPLY is refuted by the source** — `AIToken.constructor` — `INITAL_SUPPLY = 100_000_000 * 10 ** 18` (`AIToken.sol:21`) assumes 18 decimals, and `AIToken` inherits `ERC20Votes`/`ERC20Permit` without overriding `decimals()`, so the ERC20 default of 18 applies and agrees. `_mint(factory, INITAL_SUPPLY)` (`AIToken.sol:39`) mints 1.0e26, far below `type(uint256).max`. UNVERIFIED: no defect found; the original agent's premise is contradicted by `AIToken.sol:21,27,39`.** — `` — 

<!--/F-->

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

<!--F key=BootstrapPool|moveLiquidity|misattributed-to-liquiditymanager kind=LEAD agents=1-->

- **- **moveLiquidity has no caller check (record filed under the wrong contract)** — `BootstrapPool.moveLiquidity` — the raw record's own `group_key` is `LiquidityManager|moveLiquidity|unguarded-caller`; the same mechanism is itemised under LiquidityManager. `LiquidityManager.moveLiquidity()` has no caller check and no `initialized` guard; an outside caller who learns the manager address can move residual balances to the Agent. UNVERIFIED: how an attacker learns the address in production — `agentManager` is not public on `AgentFactory`.** — `` — 

<!--/F-->

<!--F key=BootstrapPool|addLiquidityToFraxswap|misattributed-to-liquiditymanager kind=LEAD agents=1-->

- **- **mini-mint truncation (record filed under the wrong contract)** — `BootstrapPool.addLiquidityToFraxswap` — the raw record's own `group_key` is `LiquidityManager|addLiquidityToFraxswap|mini-mint-rounding`; the same mechanism is itemised under LiquidityManager. `liquidityAmount / 1_000_000` and `currencyAmount / 1_000_000` truncate to zero below 1e6, then the swap loop reads zero reserves. UNVERIFIED: the minimum initial liquidity that reaches this path.** — `` — 

<!--/F-->

<!--F key=BootstrapPool|kill|fee-sweep-reverts-after-rounding kind=LEAD agents=1-->

- **Fee Sweep Reverts After Dust Buy Inflation** — `BootstrapPool.kill` — `_sweepFees` transfers `currencyTokenFeeEarned` with no cap against real balance (line 197). Same rounding that inflates the counter in `buy` (line 87). `kill` calls `_sweepFees` first (line 117), so a SafeERC20 revert blocks kill.  UNVERIFIED:  Whether the counter can exceed real balance in a funded pool without the attacker first paying more currency than a sweep would return.

<!--/F-->

<!--F key=BootstrapPool|buy|recipient-parameter-forwards kind=LEAD agents=1-->

- **Buy and Sell Forward to Arbitrary Recipient** — `BootstrapPool.buy` — `buy(uint256,address)` and `sell(uint256,address)` have no recipient bound (lines 85, 105).  UNVERIFIED:  No defect; recipient gifting is intended. Kept as a note only.

<!--/F-->

<!--F key=BootstrapPool|getAmountIn|wrong-reserve-direction kind=LEAD agents=1-->

- **Reserve Direction in getAmountIn Only a Naming Issue** — `BootstrapPool.getAmountIn` — Line 167 `(_reserveOut, _reserveIn) = getReserves();` for the currency-token branch. Assignment order is internally consistent.  UNVERIFIED:  No directional defect found; only naming is unclear.

<!--/F-->

<!--F key=BootstrapPool|phantomAmount|precision-loss kind=LEAD agents=1-->

- **Phantom Amount Truncates From Initial Price** — `BootstrapPool.phantomAmount` — Line 71 `phantomAmount = (_initialPrice * _bootstrapAmount) / 1e18;` rounds down below 1e18.  UNVERIFIED:  Magnitude of the price shortfall for real initial-price values.

<!--/F-->

<!--F key=BootstrapPool|buy|fee-on-transfer-mismatch kind=LEAD agents=1-->

- **Fee-on-Transfer Currency Breaks Reserve Accounting** — `BootstrapPool.buy` — `buy`/`sell` trust `_amountIn`, not the received balance (lines 87-88, 107-108).  UNVERIFIED:  Requires a fee-on-transfer currency token, which the owner sets; behavior of such a token not exercised.

<!--/F-->

<!--F key=BootstrapPool|sweepFees|callable-by-anyone kind=LEAD agents=1-->

- **sweepFees Callable by Any Address** — `BootstrapPool.sweepFees` — `sweepFees()` (line 190) and `_sweepFees` (line 195) have no caller check. `_sweepFees` reads `LiquidityManager(owner).owner()` and transfers a zero balance freely.  UNVERIFIED:  No value loss from unsolicited calls; recipient tolerance unproven.

<!--/F-->

<!--F key=BootstrapPool|sell|fee-accounting-inflation kind=LEAD agents=1-->

- **Sell Fee Counter Lowers Agent Reserve** — `BootstrapPool.sell` — Line 107 credits `agentTokenFeeEarned` on gross input. Line 135 subtracts it from the agent reserve.  UNVERIFIED:  No profitable drain sequence found.

<!--/F-->

<!--F key=BootstrapPool|getReserves|reserve-drift-sandwich kind=LEAD agents=1-->

- **Cumulative Fee Counters Move Reported Price** — `BootstrapPool.getReserves` — Fee counters rise every swap and reset only in `_sweepFees`. Reserves subtract them, so price drifts with volume (lines 134-135).  UNVERIFIED:  No profitable trading sequence constructed.

<!--/F-->

<!--F key=BootstrapPool|kill|permissionless-liquidity-move kind=LEAD agents=1-->

- **Anyone Can Time the Liquidity Move** — `BootstrapPool.kill` — `LiquidityManager.moveLiquidity` (line 1195 in raw) is permissionless and calls `kill()`.  UNVERIFIED:  No value loss from the timing found.

<!--/F-->

<!--F key=BootstrapPool|kill|direct-owner-manager-mismatch kind=LEAD agents=1-->

- **Directly Deployed Pool Reads Manager Owner and Reverts** — `BootstrapPool.kill` — `owner = msg.sender` in constructor (line 67). `_sweepFees` calls `LiquidityManager(owner).owner()` (line 196), which reverts for a non-manager owner.  UNVERIFIED:  No caller profits from the block; expected factory deployment.

<!--/F-->

<!--F key=BootstrapPool|getPrice|phantom-inclusion-in-migration-price kind=LEAD agents=1-->

- **Migration Price Includes Phantom Amount** — `BootstrapPool.getPrice` — `getPrice` divides `(phantomAmount + realCurrency)` by agent reserve (lines 126-127). `moveLiquidity` adds only real currency as liquidity.  UNVERIFIED:  Mispricing exploit beyond initial arbitrage not proven.

<!--/F-->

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

<!--F key=LiquidityManager|moveLiquidity|gate-skipped-zero-target kind=LEAD agents=1-->

- **Zero Liquidity Target Skips the Migration Gate** — `LiquidityManager.moveLiquidity` — `LiquidityManager.sol:109-112` accepts `_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity`; with either target at 0 it is always true, so migration runs at any reserve level. `AgentFactory.sol:112` passes `targetCCYLiquidity` from an owner-setter with no >0 check (`setTargetCCYLiquidity`).  UNVERIFIED:  Only the owner can set a zero target via `AgentFactory.setTargetCCYLiquidity`, so this needs the admin to misconfigure. No unprivileged amplifier was proven beyond the price-manipulation finding; it amplifies that mechanism and is folded into `LiquidityManager|moveLiquidity|price-manipulation`.

<!--/F-->

<!--F key=LiquidityManager|getMaxSell|integer-division-precision kind=LEAD agents=1-->

- **Double Floored Sqrt Compounds Rounding Error** — `LiquidityManager.getMaxSell` — `LiquidityManager.sol:238` `Math.sqrt(reserveOut*reserveIn) * Math.sqrt((reserveOut+tokenOut)*(reserveIn+tokenIn))` floors twice; relative error grows as the sqrt scale, biasing `maxSell` low.  UNVERIFIED:  The exact magnitude is not proven; in the test scenario (square reserves) the error is zero. Folded into `LiquidityManager|getMaxSell|wrong-formula` as a secondary mechanism; no separate standalone impact beyond that finding.

<!--/F-->

<!--F key=TokenGovernor|setProposalThresholdPercentage|wrong-variable-check conf=55 kind=FINDING agents=12-->

[55] **Threshold setter checks the old stored value, not the new one**

`TokenGovernor.setProposalThresholdPercentage` · Confidence: 55

**Description**
The setter validates the stored `proposalThresholdPercentage` instead of the incoming `_proposalThresholdPercentage`, so the "Max 10%" bound never applies to the value it writes. A passed governance proposal stores any uint32 percentage. The resulting `proposalThreshold()` can exceed total supply, which blocks every future proposal. A second mechanism: once a stored value above 1000 lands, the guard `proposalThresholdPercentage > 1000` reverts every later call, so governance cannot lower the value again and the setter is locked.

**Proof**
TokenGovernor.sol:82 `if (msg.sender != address(this)) revert NotGovernor();` gates the function to self-execution (passed proposals only). TokenGovernor.sol:83 reads the old field `if (proposalThresholdPercentage > 1000) revert InvalidThreshold();`; with the initial 1 (line 40) it passes any argument. TokenGovernor.sol:84 `proposalThresholdPercentage = _proposalThresholdPercentage;` writes unbounded. TokenGovernor.sol:76 then computes `(getPastTotalSupply(...) * proposalThresholdPercentage) / 10_000`, so `_p = 50_000` yields 5x supply and no holder can meet it. Because line 83 also reads the stored value, a stored value >1000 makes line 83 revert on every subsequent call.

**Fix**
```diff
-        if (proposalThresholdPercentage > 1000) revert InvalidThreshold(); // Max 10%
+        if (_proposalThresholdPercentage > 1000) revert InvalidThreshold(); // Max 10%
```

<!--/F-->

<!--F key=TokenGovernor|proposalThreshold|threshold-availability kind=LEAD agents=3-->

- **proposalThreshold reverts or returns zero when past supply is not yet checkpointed** — `TokenGovernor.proposalThreshold` — TokenGovernor.sol:76 `token().getPastTotalSupply(Time.timestamp() - 1)` reverts with "ERC5805: no checkpoint" if no checkpoint exists at `timestamp-1`, and returns 0 if that checkpoint is zero. AgentFactory deploys AIToken and the governor in the same flow; the first-block checkpoint at `timestamp-1` may be absent or zero. Inconsistent with `propose` timing: the function reads a past supply rather than `clock()`.  UNVERIFIED:  Whether a deploy-block / first-block window exists where a propose call reverts or sees a zero supply. Not traced against the real ERC20Votes checkpoint written by `_mint` in the AIToken constructor.

<!--/F-->

<!--F key=TokenGovernor|proposalThreshold|threshold-unit-mismatch kind=LEAD agents=1-->

- **proposalThreshold unit and documentation mismatch** — `TokenGovernor.proposalThreshold` — TokenGovernor.sol:76 divides by 10_000, so `proposalThresholdPercentage = 1` means 0.01% of supply. TokenGovernor.sol:40 comment `// 0.01%` and line 35 `proposalThresholdPercentage = 100; // 1% of supply` describe different bases. Line 83 comment "Max 10%" (value 1000) is consistent with 1e4 base, but the field doc is not.  UNVERIFIED:  Which base the deployer intends; whether the divergence is a bug or only a stale comment.

<!--/F-->

<!--F key=TokenGovernor|proposalThreshold|threshold-mismatch kind=LEAD agents=1-->

- **Small past supply drives the threshold near or to zero** — `TokenGovernor.proposalThreshold` — TokenGovernor.sol:76 `(getPastTotalSupply(Time.timestamp() - 1) * 1) / 10_000`: if past supply ever falls below 10_000, the threshold is 0 and any holder can propose. `Governor.propose` accepts a zero threshold.  UNVERIFIED:  A reachable state where past total supply is below 10_000; the fixed 1e26 initial mint and burn rights argue against it.

<!--/F-->

<!--F key=TokenGovernor|setVotingPeriod|test-config-in-production kind=LEAD agents=3-->

- **Constructor stores 5-minute period and 2-minute delay, below the setters' minimums** — `TokenGovernor.setVotingPeriod` — TokenGovernor.sol:38 `votingDelayInSeconds = 2 minutes`, line 39 `votingPeriodInSeconds = 5 minutes`. TokenGovernor.sol:93 setter rejects `_votingPeriodInSeconds < 3 days`; line 103 rejects `_votingDelayInSeconds < 12 hours`. The live values sit below every enforced minimum, so the governor runs with a 5-minute window until a proposal changes it. Commented-out production values at lines 29-32 (1 day / 7 days) show the shipped values are test settings.  UNVERIFIED:  Whether the deploy script overrides the hardcoded values; no external caller can raise the window without first passing a proposal inside the 5-minute window, and the factory owner can force stage 1 but not change these fields.

<!--/F-->

<!--F key=TokenGovernor|setVotingPeriod|inconsistent-units kind=LEAD agents=1-->

- **Initial voting period is below the setter minimum** — `TokenGovernor.setVotingPeriod` — TokenGovernor.sol:39 initialises `votingPeriodInSeconds = 5 minutes`, but line 93 requires at least 3 days. State is inconsistent with its own setter rule from deployment.  UNVERIFIED:  Impact on governance; same root as the test-config lead.

<!--/F-->

<!--F key=TokenGovernor|constructor|test-config-in-production kind=LEAD agents=1-->

- **Deployed test parameters in the constructor** — `TokenGovernor.constructor` — Lines 38-40 hardcode test values (`2 minutes`, `5 minutes`, `proposalThresholdPercentage = 1`). Commented production values (lines 29-35) are 1 day and 7 days with a 1% threshold.  UNVERIFIED:  Whether the deployment script or factory supplies different values; the contract constructor sets no override.

<!--/F-->

<!--F key=TokenGovernor|moveLiquidity|stage-gate-bypass-via-manager kind=LEAD agents=1-->

- **Unauthenticated moveLiquidity advances the agent to stage 1** — `TokenGovernor.moveLiquidity` — LiquidityManager.sol:103 `function moveLiquidity() external` has no caller check; any caller past the end-criterion (line 109) kills the pool and calls `AgentFactory(owner).setAgentStage(agent, 1)`. Agent.sol:105 `setStage` is onlyFactory; AgentFactory.sol:347 permits `agentManager[_agent]` to set stage 1, and the manager is the only such caller reachable here. TokenGovernor.sol:75 returns `type(uint256).max` while `stage() == 0`, so stage transition is the gate that unlocks proposing.  UNVERIFIED:  Whether any unprivileged caller can satisfy the end-criterion (line 109) to trigger the stage change, and whether that differs from intended governance-only stage progression. No direct harm inside TokenGovernor is proven. Folded with the LiquidityManager moveLiquidity and Agent setStage findings as the same root cause.

<!--/F-->

<!--F key=TokenGovernor|proposalThreshold|threshold-past-timestamp-reverts kind=LEAD agents=1-->

- **getPastTotalSupply at timestamp-1 may revert before first checkpoint** — `TokenGovernor.proposalThreshold` — TokenGovernor.sol:76 reads `getPastTotalSupply(Time.timestamp() - 1)`; ERC5805 reverts "no checkpoint" before the first checkpoint time. AgentFactory deploys the token and governor tightly; the deploy-block window is untested.  UNVERIFIED:  Whether a propose call in the deploy block or immediately after reverts; not confirmed on a forked chain.

<!--/F-->
