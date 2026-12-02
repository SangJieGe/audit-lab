## DESTINATIONS
RECORD 1 | Agent-setStage-stage-unlock | MERGED
RECORD 2 | Agent-setStage-stage-unlock | MERGED
RECORD 3 | Agent-setTokenURI-uri-lock | MERGED
RECORD 4 | Agent|initializeToken|missing-zero-address-check | LEAD
RECORD 5 | Agent-setStage-stage-unlock | MERGED
RECORD 6 | Agent|_implementation|proxy-selector-collision | LEAD
RECORD 7 | Agent|_implementation|proxy-selector-collision | LEAD

## FINDINGS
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

## LEADS
<!--F key=Agent|initializeToken|missing-zero-address-check kind=LEAD agents=1-->
**initializeToken Accepts Zero Address**

`Agent.initializeToken`

**Code smells**
- `if (token == AIToken(address(0))) token = _token;` has no `_token != address(0)` require (Agent.sol:79).
- Only the factory calls it during `createAgent` with a freshly deployed AIToken (AgentFactory.sol:94-95).

**Unverified**
No external caller reaches `initializeToken` with a zero address; the token is also immutable in practice because a later call is a no-op.

<!--/F-->

<!--F key=Agent|_implementation|proxy-selector-collision kind=LEAD agents=2-->
**Fallback Delegates To Factory-Controlled Default Implementation**

`Agent._implementation`

**Code smells**
- `_implementation()` returns `factory.defaultProxyImplementation()` when `proxyImplementation == 0` (Agent.sol:85-89).
- `setDefaultProxyImplementation` has `onlyOwner` and no `allowedProxyImplementation` whitelist check (AgentFactory.sol:328-331), unlike `setProxyImplementation` (Agent.sol:96).
- Any selector not implemented locally is delegatecalled into that address in the agent's storage context.

**Unverified**
Only the factory owner can change the default, so harm needs an admin to act maliciously or against intent; no concrete unprivileged amplifier or drain path was found that interrupts before harm.

<!--/F-->

## COMPLETENESS
Completeness: 5 unique (Contract, function) in raw, 5 covered in final.
