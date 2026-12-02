## DESTINATIONS
RECORD 1 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 2 | - | REJECT | /tmp/p4/src/src/AIToken.sol:39 `_mint(factory, INITAL_SUPPLY);` | INITAL_SUPPLY is fixed at 1e26 (AIToken.sol:21), so totalSupply can never drop below 10_000 and the threshold can never round to zero.
RECORD 3 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 4 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 5 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 6 | - | REJECT | /tmp/p4/src/src/AgentFactory.sol:347 `if (msg.sender == owner() || (msg.sender == agentManager[_agent] && _stage == 1)) {` | The factory owner can already call setAgentStage directly to reach stage 1, and LiquidityManager is itself the registered agentManager (deployed to agentManager[_agent] at AgentFactory.sol:179), so no caller is locked out of stage 1 and the "cannot widen window" premise does not hold.
RECORD 7 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 8 | TokenGovernor|proposalThreshold|threshold-past-timestamp-reverts | LEAD
RECORD 9 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 10 | TokenGovernor|moveLiquidity|stage-gate-bypass-via-manager | LEAD
RECORD 11 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 12 | TokenGovernor|proposalThreshold|threshold-availability | LEAD
RECORD 13 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 14 | TokenGovernor|setVotingPeriod|inconsistent-units | LEAD
RECORD 15 | TokenGovernor|proposalThreshold|threshold-mismatch | LEAD
RECORD 16 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 17 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 18 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 19 | TokenGovernor|setVotingPeriod|test-config-in-production | LEAD
RECORD 20 | TokenGovernor|proposalThreshold|threshold-availability | LEAD
RECORD 21 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 22 | TokenGovernor|proposalThreshold|threshold-availability | LEAD
RECORD 23 | TokenGovernor|setProposalThresholdPercentage|wrong-variable-check | MERGED
RECORD 24 | TokenGovernor|constructor|test-config-in-production | LEAD

## FINDINGS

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

## LEADS

<!--F key=TokenGovernor|proposalThreshold|threshold-availability kind=LEAD agents=3-->
**proposalThreshold reverts or returns zero when past supply is not yet checkpointed**

`TokenGovernor.proposalThreshold`

**Code smells**
- TokenGovernor.sol:76 `token().getPastTotalSupply(Time.timestamp() - 1)` reverts with "ERC5805: no checkpoint" if no checkpoint exists at `timestamp-1`, and returns 0 if that checkpoint is zero.
- AgentFactory deploys AIToken and the governor in the same flow; the first-block checkpoint at `timestamp-1` may be absent or zero.
- Inconsistent with `propose` timing: the function reads a past supply rather than `clock()`.

**Unverified**
Whether a deploy-block / first-block window exists where a propose call reverts or sees a zero supply. Not traced against the real ERC20Votes checkpoint written by `_mint` in the AIToken constructor.

<!--/F-->

<!--F key=TokenGovernor|proposalThreshold|threshold-unit-mismatch kind=LEAD agents=1-->
**proposalThreshold unit and documentation mismatch**

`TokenGovernor.proposalThreshold`

**Code smells**
- TokenGovernor.sol:76 divides by 10_000, so `proposalThresholdPercentage = 1` means 0.01% of supply.
- TokenGovernor.sol:40 comment `// 0.01%` and line 35 `proposalThresholdPercentage = 100; // 1% of supply` describe different bases.
- Line 83 comment "Max 10%" (value 1000) is consistent with 1e4 base, but the field doc is not.

**Unverified**
Which base the deployer intends; whether the divergence is a bug or only a stale comment.

<!--/F-->

<!--F key=TokenGovernor|proposalThreshold|threshold-mismatch kind=LEAD agents=1-->
**Small past supply drives the threshold near or to zero**

`TokenGovernor.proposalThreshold`

**Code smells**
- TokenGovernor.sol:76 `(getPastTotalSupply(Time.timestamp() - 1) * 1) / 10_000`: if past supply ever falls below 10_000, the threshold is 0 and any holder can propose.
- `Governor.propose` accepts a zero threshold.

**Unverified**
A reachable state where past total supply is below 10_000; the fixed 1e26 initial mint and burn rights argue against it.

<!--/F-->

<!--F key=TokenGovernor|setVotingPeriod|test-config-in-production kind=LEAD agents=3-->
**Constructor stores 5-minute period and 2-minute delay, below the setters' minimums**

`TokenGovernor.setVotingPeriod`

**Code smells**
- TokenGovernor.sol:38 `votingDelayInSeconds = 2 minutes`, line 39 `votingPeriodInSeconds = 5 minutes`.
- TokenGovernor.sol:93 setter rejects `_votingPeriodInSeconds < 3 days`; line 103 rejects `_votingDelayInSeconds < 12 hours`.
- The live values sit below every enforced minimum, so the governor runs with a 5-minute window until a proposal changes it.
- Commented-out production values at lines 29-32 (1 day / 7 days) show the shipped values are test settings.

**Unverified**
Whether the deploy script overrides the hardcoded values; no external caller can raise the window without first passing a proposal inside the 5-minute window, and the factory owner can force stage 1 but not change these fields.

<!--/F-->

<!--F key=TokenGovernor|setVotingPeriod|inconsistent-units kind=LEAD agents=1-->
**Initial voting period is below the setter minimum**

`TokenGovernor.setVotingPeriod`

**Code smells**
- TokenGovernor.sol:39 initialises `votingPeriodInSeconds = 5 minutes`, but line 93 requires at least 3 days.
- State is inconsistent with its own setter rule from deployment.

**Unverified**
Impact on governance; same root as the test-config lead.

<!--/F-->

<!--F key=TokenGovernor|constructor|test-config-in-production kind=LEAD agents=1-->
**Deployed test parameters in the constructor**

`TokenGovernor.constructor`

**Code smells**
- Lines 38-40 hardcode test values (`2 minutes`, `5 minutes`, `proposalThresholdPercentage = 1`).
- Commented production values (lines 29-35) are 1 day and 7 days with a 1% threshold.

**Unverified**
Whether the deployment script or factory supplies different values; the contract constructor sets no override.

<!--/F-->

<!--F key=TokenGovernor|moveLiquidity|stage-gate-bypass-via-manager kind=LEAD agents=1-->
**Unauthenticated moveLiquidity advances the agent to stage 1**

`TokenGovernor.moveLiquidity`

**Code smells**
- LiquidityManager.sol:103 `function moveLiquidity() external` has no caller check; any caller past the end-criterion (line 109) kills the pool and calls `AgentFactory(owner).setAgentStage(agent, 1)`.
- Agent.sol:105 `setStage` is onlyFactory; AgentFactory.sol:347 permits `agentManager[_agent]` to set stage 1, and the manager is the only such caller reachable here.
- TokenGovernor.sol:75 returns `type(uint256).max` while `stage() == 0`, so stage transition is the gate that unlocks proposing.

**Unverified**
Whether any unprivileged caller can satisfy the end-criterion (line 109) to trigger the stage change, and whether that differs from intended governance-only stage progression. No direct harm inside TokenGovernor is proven. Folded with the LiquidityManager moveLiquidity and Agent setStage findings as the same root cause.

<!--/F-->

<!--F key=TokenGovernor|proposalThreshold|threshold-past-timestamp-reverts kind=LEAD agents=1-->
**getPastTotalSupply at timestamp-1 may revert before first checkpoint**

`TokenGovernor.proposalThreshold`

**Code smells**
- TokenGovernor.sol:76 reads `getPastTotalSupply(Time.timestamp() - 1)`; ERC5805 reverts "no checkpoint" before the first checkpoint time.
- AgentFactory deploys the token and governor tightly; the deploy-block window is untested.

**Unverified**
Whether a propose call in the deploy block or immediately after reverts; not confirmed on a forked chain.

<!--/F-->

## COMPLETENESS
Completeness: 5 unique (Contract, function) in raw, 5 covered in final.
