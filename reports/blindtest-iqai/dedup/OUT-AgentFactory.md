## DESTINATIONS
RECORD 1 | AgentFactory-setAgentStage-silent-failure | MERGED
RECORD 2 | AgentFactory-setAgentStage-silent-failure | LEAD
RECORD 3 | AgentFactory-setAgentStage-silent-failure | LEAD
RECORD 4 | AgentFactory-createAgent-pool-parameter-init | MERGED
RECORD 5 | AgentFactory|moveLiquidity-end-criterion|zero-threshold | LEAD
RECORD 6 | AgentFactory-createAgent-deploy-readiness | LEAD
RECORD 7 | AgentFactory-setAgentStage-event-mismatch | LEAD
RECORD 8 | AgentFactory-createAgent-share-rounding | LEAD
RECORD 9 | AgentFactory-createAgent-deploy-readiness | LEAD
RECORD 10 | AgentFactory-createAgent-transfer-to-governor | LEAD
RECORD 11 | AgentFactory-setAgentStage-silent-failure | MERGED
RECORD 12 | AgentFactory-setAgentStage-silent-failure | MERGED
RECORD 13 | AgentFactory-createAgent-fee-on-transfer | LEAD
RECORD 14 | AgentFactory-createAgent-deploy-readiness | LEAD
RECORD 15 | AgentFactory-createAgent-deploy-readiness | LEAD
RECORD 16 | AgentFactory-setAgentStage-silent-failure | LEAD
RECORD 17 | AgentFactory-createAgent-share-rounding | LEAD
RECORD 18 | AgentFactory-recoverERC20-rescue-of-agent-reserves | LEAD
RECORD 19 | AgentFactory-createAgent-fee-on-transfer | LEAD
RECORD 20 | AgentFactory-createAgent-transfer-to-governor | LEAD

## FINDINGS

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

## LEADS

<!--F key=AgentFactory|createAgent|deploy-readiness kind=LEAD agents=3-->
**Empty Bytecode and Reused CREATE2 Salt Block Agent Creation**

`AgentFactory.createAgent`

**Code smells**
- `agentBytecode`, `governorBytecode` and `liquidityManagerBytecode` default to empty. `create2` of empty bytecode returns an address with no code, and `if iszero(extcodesize(_manager)) revert(0,0)` (`AgentFactory.sol:175`) reverts every `createAgent` until the owner sets all three.
- `deployAgent`, `deployGovernor` and `deployLiquidityManager` all use `uint256 salt = agents.length` (`AgentFactory.sol:159,188,208`). A retry at the same index with identical constructor arguments collides, and `agents.push` runs after all deploys.

**Unverified**
Whether the owner's deployment step always precedes first use, and whether an unprivileged actor can force a colliding index.

<!--/F-->

<!--F key=AgentFactory|setAgentStage|event-mismatch kind=LEAD agents=1-->
**Stage Event Fires for Unchanged Stage**

`AgentFactory.setAgentStage`

**Code smells**
- `Agent.setStage` runs `if (_stage > stage) stage = _stage;` but always emits `StageSet(_stage)` (`Agent.sol:105-107`). The event can report a stage that was not stored.

**Unverified**
No fund-loss path found; event consumers may misread the stage.

<!--/F-->

<!--F key=AgentFactory|createAgent|share-rounding kind=LEAD agents=2-->
**DAO and Agent Share Rounding and DAO Self-Custody**

`AgentFactory.createAgent`

**Code smells**
- `mintToDAOAmount` and `mintToAgentAmount` use integer division (`AgentFactory.sol:104-106`); remainders fold into `initialLiquidity`, so totals stay consistent.
- The DAO share transfers to `address(this)` (the factory) (`AgentFactory.sol:116`), not to a DAO address. Only `recoverERC20` can move it.

**Unverified**
Intended DAO recipient and whether the self-custody is by design.

<!--/F-->

<!--F key=AgentFactory|createAgent|transfer-to-governor kind=LEAD agents=2-->
**Agent NFT Transfer to Governor Can Revert or Traverse Proxy**

`AgentFactory.createAgent`

**Code smells**
- `agent.transferFrom(address(this), address(governance), 0)` (`AgentFactory.sol:101`) needs the governor to accept the ERC721. Without a receiver it reverts and blocks `createAgent`.
- `Agent` inherits `Proxy`, so this call may resolve to `Proxy.fallback` -> `factory.defaultProxyImplementation()` when a default is set.

**Unverified**
Whether the deployed governor bytecode includes an ERC721 receiver, and which proxy implementation the factory deploys by default.

<!--/F-->

<!--F key=AgentFactory|createAgent|fee-on-transfer kind=LEAD agents=2-->
**Fee-on-Transfer Currency Underfunds Fee and Buy**

`AgentFactory.createAgent`

**Code smells**
- `currencyToken.transferFrom(msg.sender, address(this), creationFee)` (`AgentFactory.sol:89`) does not check the received amount.
- `currencyToken.safeTransferFrom(msg.sender, address(this), _amountToBuy)` then `approve`s `_amountToBuy` to the pool (`AgentFactory.sol:123-124`); a fee-on-transfer currency leaves the balance short and the `buy` reverts or mis-accounts.

**Unverified**
Whether the deployed `currencyToken` charges a transfer fee.

<!--/F-->

<!--F key=AgentFactory|recoverERC20|rescue-of-agent-reserves kind=LEAD agents=1-->
**Owner Can Rescue Factory-Held DAO Tokens**

`AgentFactory.recoverERC20`

**Code smells**
- `recoverERC20` transfers any token, including a live `AIToken`, from the factory to `owner()` (`AgentFactory.sol:357-359`).
- `createAgent` leaves `mintToDAOAmount` of each token on the factory (`AgentFactory.sol:116`), which the owner can move.

**Unverified**
Owner-only; no unprivileged amplifier found. Potential loss if the owner acts against intent.

<!--/F-->

<!--F key=AgentFactory|moveLiquidity-end-criterion|zero-threshold kind=LEAD agents=1-->
**Zero Factory Target Makes End-Criterion Always True**

`AgentFactory.moveLiquidity-end-criterion`

**Code smells**
- `AgentFactory.targetCCYLiquidity` defaults to 0 (`AgentFactory.sol:41`). In `LiquidityManager.moveLiquidity` the check `_reserveCurrencyToken >= targetCCYLiquidity || _reserveCurrencyToken >= factoryTargetCCYLiquidity` (`LiquidityManager.sol:109-112`) passes when the factory target is 0.
- Any caller can then kill the pool right after deploy and migrate at 0 currency.

**Unverified**
Lives in `LiquidityManager`; `bootstrapPool.kill()` is `onlyOwner` where owner is the manager (not the external caller), so the immediate third-party kill trace does not hold. Only the zero-threshold default is confirmed in the factory.

<!--/F-->

## COMPLETENESS
Completeness: 5 unique (Contract, function) in raw, 5 covered in final.
