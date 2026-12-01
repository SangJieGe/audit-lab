# Security Audit Report — kinetiq

- **Target**: `code-423n4/2025-04-kinetiq`
- **Commit**: `7f29c917c09341672e73be2f7917edf920ea2adb`
- **In scope**: 11 files, 2,936 lines under `src/`
- **Methodology**: pashov/skills `solidity-auditor` v4.1, 12 parallel specialist agents
- **Date**: 2026-12-01
- **Tooling**: Foundry 1.10.1 (offline, ffi=false), solc 0.8.26

## Scope

| File | Lines |
|---|---|
| src/StakingManager.sol | 1064 |
| src/validators/ValidatorManager.sol | 500 |
| src/StakingAccountant.sol | 260 |
| src/oracles/OracleManager.sol | 470 |
| src/oracles/adapters/*.sol | 213 |
| src/validators/ValidatorSanityChecker.sol | 88 |
| src/KHYPE.sol | 130 |
| src/interfaces/*.sol | 211 |

## Summary

- Raw agent output: 45 FINDING + 80 LEAD across 12 agents
- After semantic de-duplication: **22 unique issues** (14 High/Medium, 8 Low/Info)
- No code was modified during the audit; the audited tree matches the pinned commit.

### Severity Counts

- High: 6
- Medium: 8
- Low: 8

---

# High

## H-01 — `_getExchangeRatio` mixes 18-decimal stake with 8-decimal rewards, breaking the share price

- **Contract**: `StakingAccountant` / `_getExchangeRatio`, consumed by `StakingManager.stake`, `queueWithdrawal`
- **Agents**: a1, a6, a12 (FINDING)
- **Root cause**: `totalStaked` is written from an 18-decimal `msg.value` (`recordStake`), while `totalRewards`, `totalSlashing` and `totalClaimed` are 8-decimal L1 values. `totalHYPE = totalStaked + rewardsAmount - totalClaimed - slashingAmount` (line 216) adds incompatible scales.
- **Attack / impact path**: With `totalStaked = 1e18` (1 HYPE) and any nonzero 8-decimal reward `r`, the reward contributes `r` wei to a sum of 18-decimal magnitude, i.e. it is worth `1e10` less than intended per unit. New stakers mint kHYPE at a rate that under- or over-states value by up to 10 orders of magnitude once the rate diverges from 1:1. Conversely a withdrawal path that treats the 18-decimal `kHYPEToHYPE` output as an 8-decimal L1 amount truncates by `1e10`.
- **Impact**: Incorrect mint/burn amounts; mispriced deposits and withdrawals; loss to stakers.
- **Recommendation**: Fix a single decimal base for `totalStaked`, `totalClaimed`, `totalRewards`, `totalSlashing`, and convert only at the L1 boundary.

## H-02 — `cancelWithdrawal` leaves the L1 withdrawal queued, so the same HYPE is redelegated twice

- **Contract**: `StakingManager` / `cancelWithdrawal` → `redelegateWithdrawnHYPE` (also `_processConfirmation`)
- **Agents**: a2, a10, a12 (FINDING)
- **Root cause**: `queueWithdrawal` pushes an L1 `UserWithdrawal` op for `hypeAmount` (line 293) and `_withdrawFromValidator` may pay from `hypeBuffer` and queue nothing. `cancelWithdrawal` returns the kHYPE and adds `hypeAmount` to `_cancelledWithdrawalAmount` (line 938) without removing or cancelling the matching L1 op.
- **Attack / impact path**: 1) User queues `q` and the L1 op is created. 2) Manager calls `cancelWithdrawal`, user gets kHYPE back, `_cancelledWithdrawalAmount += q`. 3) The original L1 withdrawal still executes and delivers `q`. 4) `redelegateWithdrawnHYPE` calls `_distributeStake(q, SpotDeposit)` → `sendCDeposit` + `RebalanceDeposit` for the same `q`. The same HYPE is counted as delegated twice while only one unit exists.
- **Impact**: Insolvency — `totalStaked` exceeds real backing; later withdrawals cannot be honoured.
- **Recommendation**: Remove or mark the matching `_pendingWithdrawals` entry inside `cancelWithdrawal`; do not credit `_cancelledWithdrawalAmount` when the buffer satisfied the request.

## H-03 — Any caller can rewrite `ValidatorSanityChecker` tolerances, defeating the oracle sanity gate

- **Contract**: `ValidatorSanityChecker` / `setSlashingTolerance`, `setRewardsTolerance`, `setScoreTolerance`, `setMaxScoreBound`
- **Agents**: a2, a8, a9, a10, a12 (4× FINDING)
- **Root cause**: The four setters are `external` with no `onlyRole`, owner, or initializer guard. The contract holds no access-control role at all.
- **Attack / impact path**: Attacker calls `setScoreTolerance(5000)`, `setRewardsTolerance(large)`, `setMaxScoreBound(...)`. `OracleManager.generatePerformance` then accepts arbitrarily deviating oracle reports because `checkValidatorSanity` returns valid. `ValidatorManager.updateValidatorPerformance` writes the bogus `avgRewardAmount` / `avgSlashAmount`, which feed `totalRewards` / `totalSlashing` and therefore the kHYPE exchange rate.
- **Impact**: Reward/slashing values manipulated → exchange rate manipulation → theft from stakers, or total freeze by setting impossible bounds.
- **Recommendation**: Add an owner fixed at construction and gate all four setters.

## H-04 — Unchecked subtraction in `_getExchangeRatio` halts staking and withdrawal

- **Contract**: `StakingAccountant` / `_getExchangeRatio`
- **Agents**: a11 (FINDING), a7, a10 (LEAD)
- **Root cause**: `totalStaked + rewardsAmount - totalClaimed - slashingAmount` (line 216) is plain Solidity 0.8 arithmetic with no clamp or lower bound.
- **Attack / impact path**: `reportSlashingEvent` can raise `totalSlashing` up to a validator's full balance with no cap relative to `totalStaked`. Once cumulative slashing (plus claims) exceeds `totalStaked + rewards`, the subtraction underflows and reverts. Every caller of `HYPEToKHYPE` — `stake()` and `queueWithdrawal()` — reverts.
- **Impact**: Permanent DoS of all deposits and withdrawals for every user (functional lock).
- **Recommendation**: Clamp `totalHYPE` to zero before division, and cap the slashing delta against the remaining stake.

## H-05 — `confirmWithdrawal` pays from the contract balance, letting a user draw down other stakers' buffer

- **Contract**: `StakingManager` / `confirmWithdrawal` / `_withdrawFromValidator`
- **Agents**: a10, a2 (FINDING)
- **Root cause**: `queueWithdrawal` records `hypeAmount`, and `_withdrawFromValidator` lowers `hypeBuffer` and only queues the remainder to L1. `confirmWithdrawal` later pays the full `hypeAmount` from `address(this).balance` without verifying that the buffer still covers it or that the L1 withdrawal returned.
- **Attack / impact path**: User A stakes into the buffer; user B stakes and then queues a withdrawal satisfied entirely from `hypeBuffer` (no L1 op). B confirms and is paid in full from the contract balance, which is backed by A's deposit. Repeating drains the buffer other stakers rely on.
- **Impact**: Theft of other depositors' funds; buffer insolvency.
- **Recommendation**: Track which requests are buffer-funded and pay them only from buffer accounting, or only pay from the L1 return for each request.

## H-06 — `queueWithdrawal` rounds up while `kHYPEToHYPE` rounds down, leaking value per request

- **Contract**: `StakingManager` / `queueWithdrawal` / `_convertTo8Decimals`
- **Agents**: a10, a6 (FINDING/LEAD)
- **Root cause**: `kHYPEToHYPE` rounds the HYPE amount down; `_convertTo8Decimals(hypeAmount, true)` then rounds the 8-decimal L1 amount up.
- **Attack / impact path**: For each withdrawal the user receives up to one 8-decimal unit (1e-8 HYPE) more than their kHYPE converts to. Many small requests accumulate; used at scale or by a gas-cheap loop, the pool drains by the accumulated rounding.
- **Impact**: Slow value leak from stakers to withdrawers (economic, precision).
- **Recommendation**: Round withdrawals down, or carry the remainder into `hypeBuffer`.

---

# Medium

## M-01 — `OracleManager.generatePerformance` averages cumulative counters instead of summing deltas

- **Contract**: `OracleManager` / `generatePerformance`
- **Agents**: a10 (FINDING ×2)
- **Root cause**: `avgRewardAmount = totalRewardAmount / validOracleCount` (line 356), but adapters report **cumulative** totals. The average of cumulative counters is not the increment.
- **Impact**: Reward and slashing amounts per epoch are scaled by `1/validOracleCount` and inconsistent when oracles disagree; `totalRewards` under- or over-counts, distorting the exchange rate.
- **Recommendation**: Track per-oracle last counters and sum `(current - last)` deltas; divide only the score.

## M-02 — Stale/failing oracle drops its whole counter delta permanently

- **Contract**: `OracleManager` / `generatePerformance`
- **Agents**: a10 (FINDING)
- **Root cause**: Skipped or throwing oracles (`continue` at 312-318, `catch` at 338) are excluded from the average while `previousRewards` still reflects the full prior aggregate; when they recover only the last increment is counted.
- **Impact**: `totalRewards` permanently under-counts rewards accumulated while an oracle was stale → stakers receive less than owed; invariant `totalRewards == Σ reported` breaks.
- **Recommendation**: Persist per-oracle counters and reconcile deltas on recovery.

## M-03 — `deauthorizeStakingManager` drops a token from the supply sum but keeps its stake in the totals

- **Contract**: `StakingAccountant` / `deauthorizeStakingManager` / `_getExchangeRatio`
- **Agents**: a5, a10, a12 (FINDING/LEAD)
- **Root cause**: `deauthorizeStakingManager` removes the kHYPE token from `_uniqueTokens` (which feeds the supply denominator) but `totalStaked`, `totalClaimed` and `totalRewards` remain global.
- **Attack / impact path**: With two managers, deauthorizing one halves the supply denominator while the numerator is unchanged → the remaining kHYPE rate doubles. Holders of the remaining token withdraw at twice the real value and drain the deauthorized manager's stake.
- **Impact**: Theft of the remaining managers' stake; exchange-rate inflation.
- **Recommendation**: Keep the token in `_uniqueTokens` while its stake is counted, or subtract that manager's stake in the same call.

## M-04 — `ValidatorSanityChecker` can be pinned to reject *every* validator (sanity-bound DoS component of H-03)

- **Contract**: `ValidatorSanityChecker` / `setMaxScoreBound` / `checkValidatorSanity`
- **Agents**: a7, a10, a8 (FINDING/LEAD)
- **Root cause**: `setMaxScoreBound` only requires `> 0`; a value below real validator scores makes every sanity check fail. Distinct from H-03's "accept bad data" direction — this is the "reject all" direction.
- **Impact**: `generatePerformance` reverts for all validators → rewards/slashing stop → exchange rate freezes.
- **Recommendation**: Bound the setters against sane ranges and gate them (same owner fix as H-03).

## M-05 — `MIN_VALID_ORACLES` can exceed the active oracle count, reverting every `generatePerformance`

- **Contract**: `OracleManager` / `setMinValidOracles` / `generatePerformance`
- **Agents**: a9, a10 (FINDING/LEAD)
- **Root cause**: `setMinValidOracles` accepts any `> 0` with no comparison against the number of active oracles; `require(validOracleCount >= MIN_VALID_ORACLES)` (line 348) then always fails, and a zero divisor is also reachable.
- **Impact**: Reward and slashing reporting halts for all validators (functional lock).
- **Recommendation**: Cap the minimum at the active-oracle count and reject deactivations that drop below it.

## M-06 — Withdrawal fee leaves both the fee kHYPE and the fee HYPE in the pool

- **Contract**: `StakingManager` / `queueWithdrawal` / `_processConfirmation` / `StakingAccountant._getExchangeRatio`
- **Agents**: a8 (FINDING)
- **Root cause**: `_processConfirmation` burns only `postFee` kHYPE and moves `fee` kHYPE to the treasury, but the corresponding fee HYPE is neither removed from `totalStaked` nor reflected in `totalClaimed`, so the ratio still treats it as backing.
- **Impact**: The treasury's fee kHYPE is a claim on HYPE that the remaining stakers' ratio still values as theirs → double-counted claim; protocol over-issues value.
- **Recommendation**: Send the fee HYPE to the treasury and reduce `totalClaimed` by the fee, or otherwise keep fee accounting consistent.

## M-07 — `_distributeStake` requires divisibility while the dust buffer logic below is unreachable

- **Contract**: `StakingManager` / `_distributeStake`
- **Agents**: a9, a10, a12 (FINDING/LEAD)
- **Root cause**: `require(amount % 1e10 == 0)` (line 441) runs before the remainder branch (lines 460-472) that is meant to keep sub-`1e10` dust in `hypeBuffer`. Any stake not a multiple of `1e10` reverts; the buffer remainder path never executes.
- **Impact**: DoS for non-aligned `msg.value`; the intended buffer fallback is dead code, so the exit-liquidity buffer never gets dust as designed.
- **Recommendation**: Remove the `require` and let the remainder branch handle dust, or enforce divisibility at the UI/minimum level.

## M-08 — `_convertTo8Decimals`/`_distributeStake` truncation leaves HYPE on the L1 spot balance untracked by the buffer

- **Contract**: `StakingManager` / `_distributeStake`
- **Agents**: a10, a12 (FINDING/LEAD)
- **Root cause**: The full 18-decimal `msg.value` is sent to L1 and truncated to 8 decimals; the sub-`1e10` remainder sits in the L1 spot balance but `hypeBuffer` is not credited, so the contract balance is short by that remainder.
- **Impact**: Accounting drift; the promised buffer liquidity is short by the accumulated dust, eventually a claim the contract cannot pay.
- **Recommendation**: Move the odd wei to `hypeBuffer` before the L1 call (or combine with M-07's fix).

---

# Low / Informational

## L-01 — `ValidatorManager.reportRewardEvent` / `reportSlashingEvent` lack a `whenNotPaused` check

- **Agents**: a2. Reward/slashing totals can change while the system is paused; the pause invariant is not enforced on the oracle-report path. **Rec**: add `whenNotPaused`.

## L-02 — `ValidatorManager.getDelegation` reverts on an inactive validator, blocking stake/withdraw

- **Agents**: a3, a6, a9, a12. `deactivateValidator` does not clear `delegations`, so `stake()`/`queueWithdrawal()` revert until an admin re-sets the delegation. **Rec**: clear or migrate the delegation on deactivate.

## L-03 — `ValidatorManager.validatorAt` pairs an index-map address with an array position

- **Agents**: a9, a10, a11. `_validatorIndexes.at(index)` address is combined with `_validators[index]` data; correct only while the two orders coincide (no removal exists today). **Rec**: derive both from the same source.

## L-04 — `PauserRegistry.deauthorizeContract`/`authorizeContract` leave a stale `isPaused` flag

- **Agents**: a8, (a6). A re-authorized contract can come back paused. **Rec**: clear the flag on deauthorize/authorize.

## L-05 — `KHYPE._update` `whenNotPaused` blocks `mint`/`burn`, freezing `confirmWithdrawal`/`stake`

- **Agents**: a8. A pause intended for transfers also stops mint and burn. **Rec**: scope the pause to transfers, not supply changes.

## L-06 — `StakingManager.rescueToken` cannot recover native HYPE despite its docstring

- **Agents**: a10. `address(0)` path calls `IERC20.safeTransfer` and reverts; erroneously sent HYPE is unrecoverable. **Rec**: implement the native branch.

## L-07 — `withdrawTokenFromSpot` silently no-ops for the HYPE token id

- **Agents**: a11. Returns without revert/event when `tokenId == HYPE_TOKEN_ID`; treasury caller gets false success. **Rec**: revert or emit an explicit no-op event.

## L-08 — `executeEmergencyWithdrawal` moves stake with no accounting update (and rounds up)

- **Agents**: a9, a11. No `totalStaked`/`totalQueuedWithdrawals`/`hypeBuffer` change; `_convertTo8Decimals(amount, true)` rounds up contrary to its comment. **Rec**: reconcile accounting and round down.

---

## Out of Scope / Notes

- The repo ships `4naly3er-report.md` and an `audits/` directory in-tree; these were excluded from the audit workspace and are not treated as ground truth.
- Several raw LEADs referenced the `L1_HYPE_CONTRACT` external behaviour which cannot be verified from this repository alone (e.g. whether a failed EVM→spot credit still mints kHYPE). These are recorded as unproven leads in the appendix and not promoted to findings.

## Appendix — Promoted / Demoted Raw Blocks

- 45 FINDING + 80 LEAD raw blocks were reduced to the 22 issues above. The most-duplicated clusters: `ValidatorSanityChecker` unauthenticated setters (13 raw blocks), `cancel`→`redelegate` double-count (15), oracle averaging (15), decimal-scale (8), buffer/locked funds (10), deauthorize ratio (9), dust/truncation (6).
- Two agents (`a2`, `a6`) specifically tried to rule out false positives (double-confirm bitmap reuse, index misuse) and reported clean where applicable.
