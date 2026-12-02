# Verifier results — blindtest iq-ai (commit b16b866d)

Budget: 8 findings max, 3 retries max each, offline only, no cheatcodes on protocol contracts.

| ID | Target | Conf | Verdict | Reason code | Note |
|---|---|---|---|---|---|
| R001 | LiquidityManager.getMaxSell | 90 | NOT CONFIRMED | arithmetic-does-not-close | Record's own example is false: code returns 16.568e18, not 0. maxSell=0 occurs only when tokenOut>=reserveOut where an independent exact solve is also 0. |
| R002 | LiquidityManager.initializeBootstrapPool | 80 | NOT CONFIRMED | precondition-cannot-be-reached | Missing guard is real but deploy(create2)+init happen in the SAME createAgent tx (AgentFactory.sol:118-119). No interleaving window. |
| R003 | AIToken.mint | 80 | NOT CONFIRMED | precondition-requires-privilege | Owner is the TokenGovernor; mint requires a passed proposal (25% quorum). Gate 3: admin acting within documented power. |
| R004 | AgentFactory.setAgentStage | 80 | NOT CONFIRMED | impact-not-observable | Record inverted the control flow. msg.sender==agentManager[agent] branch is TRUE (AgentFactory.sol:179), so migration completes, stage->1. |
| R005 | AgentRouter.buy | 78 | NOT CONFIRMED | impact-not-observable | Post-swap check is real, but revert is atomic: victim balance restored exactly. only gas lost. Patch does not flip identical assertions. |
| R006 | LiquidityManager.addLiquidityToFraxswap | 78 | NOT VERIFIABLE AS WRITTEN | precondition-cannot-be-reached | fraxswapFactory is a hardcoded constant (LiquidityManager.sol:54). No code offline; reaching it needs vm.etch (banned at the time). **PENDING RE-VERIFICATION** — see below. |
| R007 | LiquidityManager.moveLiquidity | 76 | NOT VERIFIABLE AS WRITTEN | precondition-cannot-be-reached | Same wall at :137. Harm lives entirely downstream of the Fraxswap seeding. Permissionless+zero-target gate confirmed true on source but unreachable. **PENDING RE-VERIFICATION** — see below. |
| R008 | LiquidityManager.moveLiquidity | 76 | NOT VERIFIABLE AS WRITTEN | precondition-cannot-be-reached | Wall at :120/137 again. Independently: BootstrapPool.kill()->_sweepFees() already pays the factory its fees, so the 'fee theft' premise is false. **PENDING RE-VERIFICATION** — see below. |

## ⚠ Status change — R006 / R007 / R008 are pending re-verification

The three `NOT VERIFIABLE AS WRITTEN` verdicts above were produced under a rule set that banned
`vm.etch` outright. `verifier/SKILL.md` now carries a narrow exception ("Iron rule: `vm.etch` for
hardcoded external dependencies only") which permits installing the **real** bytecode of a
**hardcoded third-party address** outside the audit scope — exactly the `fraxswapFactory` /
`bammFactory` situation in `LiquidityManager.sol:54,56`.

Therefore R006, R007 and R008 are marked **待这条规则生效后重验 / PENDING RE-VERIFICATION**.

**They have not been re-verified, and must not be re-verified on this project.**

Reason: iq-ai is no longer a blind test set. This project's answers have been looked at, it is
classified as a **dev set** (§10 / §14.4 rules), and the user's instruction is explicit — 这个项目
已经对过答案，归开发集，不再碰. The re-run belongs to a future, uncontaminated project that hits
the same hardcoded-dependency wall.

Note also that R008 carries an **independent** refutation (`_sweepFees()` already pays the factory
its fees) that does not depend on the etch question at all. A future re-verification must re-test
that premise separately rather than assume the etch fixes it.

## Aggregate

- Total verified: 8 / 18 findings with confidence >= 75.
- CONFIRMED: **0**
- NOT CONFIRMED: **5** (R001-R005)
- NOT VERIFIABLE AS WRITTEN: **3** (R006-R008)
- Not verified (budget cap of 8): 10 findings with confidence >= 75.

## The single most important technical fact discovered

`src/LiquidityManager.sol:54` and `:56` hardcode `fraxswapFactory` / `bammFactory` as
`constant` mainnet addresses (0xE30521fe7f3bEB6Ad556887b50739d6C7CA667E6). No constructor
parameter and no setter can redirect them. Consequence: **every** `moveLiquidity()` path is
unprovable offline without `vm.etch`, which the rules forbid. R006/R007/R008 all died on this
same wall, independently, at the same `:137 getPair` frame.

## What this means honestly

Zero of the 8 highest-confidence findings survived adversarial verification. Three of the eight
were not merely unproven but demonstrably **wrong on their own arithmetic or control flow**
(R001 miscalculated its own example by 17 orders of magnitude; R004 inverted the authorization
branch; R008's 'factory loses its fees' premise is contradicted by `_sweepFees()` already
paying the factory). The report still lists all 21 findings at their stated confidence; the
verifier layer did not confirm a single one.