# phase4-blind-loopfi — agent-13 (quantity-conservation) output stats

Validation project: **loopfi** (`code-423n4/2024-10-loopfi`), SHA `d67538652ba9d5447d9c09aeb5d8d0362faeafb3`
In-scope: 54 files / ~8,278 LOC. Answers quarantined outside the worktree (`/tmp/loopfi-quarantine/`), not read.

## Full run
- 13/13 agents completed (agents 07/08 timed out on first dispatch at the 600s cap; re-run individually with an explicit time-box and completed in 81s / 64s).
- Raw outputs: batch1.md (a01-03), batch2.md (a04-06), batch3.md (a07-09), batch4.md (a10-12), batch5.md (a13).
- Corpus: **27 FINDING + 83 LEAD = 110 blocks** across all 13 agents.

## agent-13 (quantity-conservation) — own output
Produced **3 FINDING + 5 LEAD = 8 blocks**, all tagged `bug_class: quantity-conservation`.

| # | contract.function | kind | disposition | why |
|---|---|---|---|---|
| 1 | SwapAction.swap | FINDING | **dropped (duplicate)** | a05/a12 already raise exact-out residual mismatch + refund misattribution on the same function; same root (refund from contract balance). |
| 2 | SwapAction.pendleJoin | FINDING | **dropped (duplicate)** | a03 (balance-drain-of-all-tokens) + a06 (unvalidated-swap-recipient) cover "spends balanceOf(this)". |
| 3 | PoolAction.updateLeverJoin | FINDING | **merged, survives as evidence** | only a06 (index-offset-logic) touches it, same defect; a13 supplies the array-length/index proof → merged into the single report item. |
| 4 | CDPVault.liquidatePosition | LEAD | **dropped (duplicate)** | subsumed by a08 FINDING liquidation-branch-asymmetry + 10 others on this function. |
| 5 | CDPVault.calcDecrease | LEAD | **SURVIVES (unique)** | no other agent reports quota-interest double-count in calcDecrease. Standalone report item. |
| 6 | RewardManager._updateRewardIndex | LEAD | **dropped (duplicate)** | a03/a10/a12 already report balance-delta / truncation / underflow here. |
| 7 | PositionAction4626._onDecreaseLever | LEAD | **dropped (duplicate)** | a06 FINDING (token-amount-confusion) + a08 (unit-asymmetry) cover whole-balance/unit confusion. |
| 8 | PoolV3._withdraw | LEAD | **SURVIVES (unique)** | no other agent reports the unchecked treasury-split in _withdraw. Standalone report item (LEAD). |

### Tally
- **8 blocks produced.** Of these, **2 are invalid** (never enter the report at all): none — all 8 are legitimate code observations with real line evidence.
- **Survive into final report: 2** (calcDecrease LEAD, PoolV3._withdraw LEAD) — both UNIQUE to agent-13.
- **Merged into a report item with another agent: 1** (updateLeverJoin).
- **Dropped as duplicates of higher-level report items: 5.**
- Net: **~2/8 (25%) of agent-13's blocks become standalone report items; 0 of its 3 FINDINGs survive as standalone** (all 3 FINDINGs were duplicates of findings other agents already raised). Its unique value is in the LEADs it landed on functions other agents under-covered (CDPVault.calcDecrease quota-interest accounting, PoolV3._withdraw treasury split).

## Noise spot-check (2-3 raw blocks, verbatim)
- **SwapAction.pendleJoin (FINDING, dropped as duplicate):** "Line 4365 sets `input.netTokenIn = IERC20(input.tokenIn).balanceOf(address(this))` — it uses the proxy's entire token balance, ignoring the `swapParams.amount` actually transferred in for this swap." → This is a real code smell BUT it is the same defect a03/a06 already flagged, so the role added a *duplicate*, not new signal here. Representative of the ~5 dropped blocks: true-but-redundant.
- **CDPVault.calcDecrease (LEAD, SURVIVED, unique):** "In partial repayment, quota interest handling sets `profit += amountToRepay` then `amountToRepay = 0` and `newCumulativeQuotaInterest = cumulativeQuotaInterest - quotaInterestPaid`. When the payment only partially covers quota interest, the full paid amount is credited to `profit` while debt principal is reduced by 0, ... counting the same tokens once toward pool revenue and once toward the debtor's accrued-interest balance." → Genuinely novel to this role; no other agent found the quota-interest double-count. This is the positive signal for the role.
- **CDPVault.liquidatePosition (LEAD, dropped as duplicate):** "Because takeCollateral is forced to full position, repayAmount is recomputed from full collateral; `loss` is computed against total debt. Confirm partial-liquidation entry is not silently escalated to full collateral seizure." → Hedged/需要确认 noise; the function already had 11 blocks from other agents. Representative of low-yield restatement on a heavily-covered function.

## Caveat
Coverage was time-boxed (~8 min) per agent, so sources scanned to ~line 6400/8547 in a13's case; the last ~2,100 lines (PRBProxy/PRBProxyRegistry/liquidator/interfaces) were not fully read. Stats reflect a time-boxed blind pass, not exhaustive coverage.
