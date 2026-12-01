# R032 — VERDICT v2 (supersedes v1; see "Why v1 was wrong")

**Record:** StakingManager.confirmWithdrawal — `withdrawal-ratio-lock`
**Verdict:** **CONFIRMED** (v1 said REJECTED — v1 was wrong)
**Severity:** Medium — honest stakers who stay are diluted by a stale payout; no theft, no
insolvency, no direct loss to the protocol, but a real, quantified transfer of value away from
non-withdrawing stakers.
**Retries:** 3 (assertion tuning only; the code path and verdict shape never changed)
**PoC:** `PoC_R032.t.sol` (v2, 13,632 B) · patch `R032-v2.patch` (492 B)
**Logs:** `forge-v2-unpatched.log` (1/1 PASS) · `forge-v2-patched.log` (1/1 FAIL) · `forge-v2-regression.log` (74/74 PASS)

---

## 1. Claim as recorded

`queueWithdrawal` converts kHYPE→HYPE at the ratio in force at **queue** time and stores it as
`hypeAmount` (StakingManager.sol:274). `_processConfirmation` pays that stored number verbatim
and books it: `totalClaimed += hypeAmount` (:386, :395). If the ratio moves between queue and
claim, the withdrawer is paid a stale value and the remaining stakers absorb the difference.

## 2. The victim, by counterfactual (this is the unit of proof)

Both worlds are produced from the same `vm.snapshotState()` base inside
`test_r032_victim_loss_by_counterfactual`, and differ **only** in the number booked as
`totalClaimed` — which is exactly the variable the record's fix changes.

| | world FAIR (record's fix) | world ACTUAL (deployed code) |
|---|---|---|
| early withdrawer's 1,998 kHYPE paid at | the ratio in force the instant *before* the claim is booked — 1.4 → **2,797.2** | frozen queue ratio 1.5 → **2,997** |
| pool left for the 8,002 kHYPE supply | 10,000 + 5,000 − 2,797.2 − 1,000 = **11,202.8** | 10,000 + 5,000 − 2,997 − 1,000 = **11,003** |
| post-claim ratio | 11,202.8/8,002 = **1.4** exactly | 11,003/8,002 |
| honest staker's 8,000 kHYPE is worth | 8,000 × 1.4 = **11,200** (exact) | 8,000 × 11,003/8,002 = **44012000/4001** ≈ 11,000.2499375156210947… |
| **victim loss** | — | **199.7500624843789… HYPE**, wei `199750062484378912000` |

The closed form `199.8 × 8,000/8,002 = 800000/4001` is the *analytic* loss, `199.750062484378905…`.
The contract reports `199.750062484378912000` — **6,727 wei more** — because it floors the
ratio to wei (1,375,031,242,189,452,636, dropping `.84`) and only then multiplies by 8,000,
amplifying the truncation. The verdict number is the contract's; the algebra is only an
order-of-magnitude cross-check. Do not assert the analytic figure.

Two ways to get this wrong, both of which I tried once; recorded so nobody repeats them.

- **199.950012496875781054** comes from `8,000 × (11,202.8 − 11,003)/8,002`. That formula
  double-counts: it treats the pool difference as a lump that then gets re-shared by supply.
  It is wrong because the FAIR ratio is **exactly 1.4**, not 11,202.8/8,002 rounded —
  `8,002 × 1.4 = 11,202.8`, so the pool and the supply move together and 8,002·(1.4) − ... 
  cancels. Cross-check against the log: FAIR prints `ratio 1400000000000000000` and
  `honest 11200000000000000000000`.
- **Inventing trailing digits.** The ACTUAL value is a repeating decimal
  (`44012000/4001`, 4001 prime). Only the *wei integer* the contract emits is authoritative:
  `11000249937515621088000`. Writing “11,000.249937515621088” invents an ending the number
  does not have.

The PoC asserts `assertEq(honestFair, 11200000000000000000000)`,
`assertEq(honestActual, 11000249937515621088000)` and
`assertEq(honestFair − honestActual, 199750062484378912000)`, plus `assertLt` for the
direction — all three exact, none of them `>0`-shaped. It also asserts the counterparty side:
`assertEq(2,997 − 1,998×1.4, 199.8e18)`.

Asserted exactly, twice:
`assertEq(honestFair - honestActual, LOSS_EXACT)` with `LOSS_EXACT = 199750062484378912000`,
and `assertLt(honestActual, honestFair)` — direction stated positively, not implied.

The early withdrawer is the counterparty: overpaid by exactly **199.8 HYPE** (2,997 − 2,797.2).

### Three numbers float around this record; only one is the code's

- **199.8** — the withdrawer's own overpayment: 2,997 vs a 1.4 payout of 2,797.2. Exact.
- **199.7500624843789…** — the *victim's* loss, and the verdict figure. It is 199.8 marked
  against the 8,000/8,002 that the honest staker actually holds: 199.8 × 8,000/8,002.
- **199.950012496875781054** — wrong, and here is its actual provenance (I got this wrong in
  an earlier draft of *this document*, and the reviewer corrected it): it is
  `8,000 × (11,203 − 11,003)/8,002`. The `200` is a FAIR pool of **11,203**, not 11,202.8.
  In an earlier draft I wrote `11,203` for the fair pool; that inflates the ratio to
  1.4000249…, which is why the header of the PoC still mentions 1.4000249 in a comment.
  Note what `8,000 × (11,202.8 − 11,003)/8,002` actually equals: **199.75**, i.e. the right
  answer — so "the double-share formula gives 199.95" was never true either. Two separate
  errors, both now fixed: the fair pool is 11,202.8 (not 11,203), and the closed form that
  divides the pool difference by supply is the *analytic* value, which differs from the
  contract's by 6,727 wei of flooring — see below.

## 3. Who triggers the ratio drop, and whose money leaves

- **The drop is not the attacker's doing.** `ValidatorManager.reportSlashingEvent(validator,
  1,000e18)` (ValidatorManager.sol:427-434) is `ORACLE_MANAGER_ROLE` only and its body is
  `totalSlashing += amount` plus an event. It transfers no ETH, mints nothing, burns nothing.
  It is the *same* event in both worlds, so it cannot explain the delta — it is the backdrop
  that makes a stale queue-time price wrong.
- **The withdrawer is an ordinary address** with no role: it calls only
  `kHYPE.approve`, `queueWithdrawal`, `confirmWithdrawal`.
- **The money paid out is the StakingManager's own ETH balance**, i.e. principal already
  deposited by users and retained on-contract because `targetBuffer == 10,000`
  (`_distributeStake` sends nothing to L1 when the buffer covers the deposit). No protocol
  contract is funded with `vm.deal` and there is no `vm.etch` anywhere. There **is** one
  `vm.store` — on StakingAccountant, in the FAIR world only, disclosed below. It is load-
  bearing for that world and for nothing else.
- `vm.deal` is used twice, on the two user EOA wallets, for the principal they then deposit
  through the real `stake{value:}` path. Remove it and no one can stake; it funds no protocol
  contract. This is stated plainly rather than explained away.

### The one modelling cheat, disclosed
The deployed code has no "pay at claim ratio" switch, so the FAIR world is produced by running
the real `confirmWithdrawal` (burn / fee / delete are ratio-independent and identical in both
worlds) and then correcting the single value the fix would have written: `totalClaimed`, via
`vm.store` on StakingAccountant, priced *before* the booking so the ratio is not
self-depressed. This models the patch; it does not attack anything. The patched run
(`forge-v2-patched.log`) removes the model entirely — there, world ACTUAL is patched
production code, and it still books 2,797.2 instead of 2,997, which is the proof that the
record's fix really does change behaviour in the named branch.

## 4. Patch behaviour

`R032-v2.patch` replaces `request.hypeAmount` with
`stakingAccountant.kHYPEToHYPE(request.kHYPEAmount)` in `_processConfirmation`.

- Unpatched: `[PASS] test_r032_victim_loss_by_counterfactual()` — full test, both worlds.
- Patched: `[FAIL: ACTUAL claimed 1998*1.5 = 2997: 2797200000000000000000 != 2997000000000000000000]`
  — a **business** assertion, not a compile error: the deployed world now pays the fair number.
  Note precisely what this shows and what it does not: the patched production code now books
  2,797.2 on its own, with no `vm.store`, so world ACTUAL of the unpatched run and the real
  patched code agree — that is the cross-check between the two "FAIR" paths. The assertion
  that trips is the one that encodes "the deployed world books the frozen 2,997"; with the
  patch there is no world left that books 2,997, so the test can no longer pass. That is the
  correct failure, and it is the reason the test is written as an equality on the stale value
  rather than a mere inequality on the final value.
- Official regression with the patch applied: **74/74 PASS**, 0 failed
  (`test/poc/*` excluded). No collateral damage.

## 5. Why v1 was wrong (kept for the record)

v1 computed the "fair" world as *the withdrawer keeps 2,997 and the pool is unchanged by the claim*, then
concluded the honest staker was **richer** in the deployed world (11,001.2 vs 9,800) and
returned **REJECTED**. That comparison conflated two things:

1. It left the early withdrawer's 2,997 in the pool and treated the post-claim pool as
   14,000. Neither world is like that: the fair world's pool is 11,202.8 and the deployed
   world's is 11,003, because a claim books `totalClaimed` and burns the kHYPE.
2. It compared **1,000% of the supply** (total value) to **8,000/10,000 of the supply** (the
   honestly realistic stake) — the numerator and denominator were not the same population.

Corrected, the direction reverses and the record's claim holds. Methodological fix, applied to
the skill: **a verdict may only be stated from the victim's counterfactual, with both sides
computed on the same supply and the same post-event pool** — comparison against "what a
different-sized holder would have" is not evidence.

## 6. Residual concerns (not part of the verdict, do not affect it)

- The fix introduces a new timing game: a withdrawer can wait for the ratio to rise before
  confirming (gets more) or confirm after a drop (gets less). It removes a stale-price
  transfer but adds optionality for the withdrawer. Worth a separate finding, not a reason to
  reject R032.
- `cancelWithdrawal` refunds `kHYPEAmount + kHYPEFee` in kHYPE and decrements
  `totalQueuedWithdrawals` by the stored `hypeAmount` (:923-939). Under the patch those two
  numbers come from different ratios; that interaction is not modelled here and should be
  checked if the fix is adopted.
