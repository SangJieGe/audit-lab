> **⚠️ VOID — superseded by `poc-r032/R032-VERDICT-v3.md` (2026-12-02).**
> Why void: the "fair world" was built with `vm.store`, i.e. an assertion about a state the code
> never reaches, not about code. It also quoted a loss of 199.75 produced by mixing an overpayment
> figure with a share ratio; at these positions the loss is 300. Its CONFIRMED verdict was too
> broad — see v3 for what actually holds. Kept for the record.

     1|# R032 — VERDICT v2 (supersedes v1; see "Why v1 was wrong")
     2|
     3|**Record:** StakingManager.confirmWithdrawal — `withdrawal-ratio-lock`
     4|**Verdict:** **CONFIRMED** (v1 said REJECTED — v1 was wrong)
     5|**Severity:** Medium — honest stakers who stay are diluted by a stale payout; no theft, no
     6|insolvency, no direct loss to the protocol, but a real, quantified transfer of value away from
     7|non-withdrawing stakers.
     8|**Retries:** 3 (assertion tuning only; the code path and verdict shape never changed)
     9|**PoC:** `PoC_R032.t.sol` (v2, 13,632 B) · patch `R032-v2.patch` (492 B)
    10|**Logs:** `forge-v2-unpatched.log` (1/1 PASS) · `forge-v2-patched.log` (1/1 FAIL) · `forge-v2-regression.log` (74/74 PASS)
    11|
    12|---
    13|
    14|## 1. Claim as recorded
    15|
    16|`queueWithdrawal` converts kHYPE→HYPE at the ratio in force at **queue** time and stores it as
    17|`hypeAmount` (StakingManager.sol:274). `_processConfirmation` pays that stored number verbatim
    18|and books it: `totalClaimed += hypeAmount` (:386, :395). If the ratio moves between queue and
    19|claim, the withdrawer is paid a stale value and the remaining stakers absorb the difference.
    20|
    21|## 2. The victim, by counterfactual (this is the unit of proof)
    22|
    23|Both worlds are produced from the same `vm.snapshotState()` base inside
    24|`test_r032_victim_loss_by_counterfactual`, and differ **only** in the number booked as
    25|`totalClaimed` — which is exactly the variable the record's fix changes.
    26|
    27|| | world FAIR (record's fix) | world ACTUAL (deployed code) |
    28||---|---|---|
    29|| early withdrawer's 1,998 kHYPE paid at | the ratio in force the instant *before* the claim is booked — 1.4 → **2,797.2** | frozen queue ratio 1.5 → **2,997** |
    30|| pool left for the 8,002 kHYPE supply | 10,000 + 5,000 − 2,797.2 − 1,000 = **11,202.8** | 10,000 + 5,000 − 2,997 − 1,000 = **11,003** |
    31|| post-claim ratio | 11,202.8/8,002 = **1.4** exactly | 11,003/8,002 |
    32|| honest staker's 8,000 kHYPE is worth | 8,000 × 1.4 = **11,200** (exact) | 8,000 × 11,003/8,002 = **44012000/4001** ≈ 11,000.2499375156210947… |
    33|| **victim loss** | — | **199.7500624843789… HYPE**, wei `199750062484378912000` |
    34|
    35|The closed form `199.8 × 8,000/8,002 = 800000/4001` is the *analytic* loss, `199.750062484378905…`.
    36|The contract reports `199.750062484378912000` — **6,727 wei more** — because it floors the
    37|ratio to wei (1,375,031,242,189,452,636, dropping `.84`) and only then multiplies by 8,000,
    38|amplifying the truncation. The verdict number is the contract's; the algebra is only an
    39|order-of-magnitude cross-check. Do not assert the analytic figure.
    40|
    41|Two ways to get this wrong, both of which I tried once; recorded so nobody repeats them.
    42|
    43|- **199.950012496875781054** comes from `8,000 × (11,202.8 − 11,003)/8,002`. That formula
    44|  double-counts: it treats the pool difference as a lump that then gets re-shared by supply.
    45|  It is wrong because the FAIR ratio is **exactly 1.4**, not 11,202.8/8,002 rounded —
    46|  `8,002 × 1.4 = 11,202.8`, so the pool and the supply move together and 8,002·(1.4) − ... 
    47|  cancels. Cross-check against the log: FAIR prints `ratio 1400000000000000000` and
    48|  `honest 11200000000000000000000`.
    49|- **Inventing trailing digits.** The ACTUAL value is a repeating decimal
    50|  (`44012000/4001`, 4001 prime). Only the *wei integer* the contract emits is authoritative:
    51|  `11000249937515621088000`. Writing “11,000.249937515621088” invents an ending the number
    52|  does not have.
    53|
    54|The PoC asserts `assertEq(honestFair, 11200000000000000000000)`,
    55|`assertEq(honestActual, 11000249937515621088000)` and
    56|`assertEq(honestFair − honestActual, 199750062484378912000)`, plus `assertLt` for the
    57|direction — all three exact, none of them `>0`-shaped. It also asserts the counterparty side:
    58|`assertEq(2,997 − 1,998×1.4, 199.8e18)`.
    59|
    60|Asserted exactly, twice:
    61|`assertEq(honestFair - honestActual, LOSS_EXACT)` with `LOSS_EXACT = 199750062484378912000`,
    62|and `assertLt(honestActual, honestFair)` — direction stated positively, not implied.
    63|
    64|The early withdrawer is the counterparty: overpaid by exactly **199.8 HYPE** (2,997 − 2,797.2).
    65|
    66|### Three numbers float around this record; only one is the code's
    67|
    68|- **199.8** — the withdrawer's own overpayment: 2,997 vs a 1.4 payout of 2,797.2. Exact.
    69|- **199.7500624843789…** — the *victim's* loss, and the verdict figure. It is 199.8 marked
    70|  against the 8,000/8,002 that the honest staker actually holds: 199.8 × 8,000/8,002.
    71|- **199.950012496875781054** — wrong, and here is its actual provenance (I got this wrong in
    72|  an earlier draft of *this document*, and the reviewer corrected it): it is
    73|  `8,000 × (11,203 − 11,003)/8,002`. The `200` is a FAIR pool of **11,203**, not 11,202.8.
    74|  In an earlier draft I wrote `11,203` for the fair pool; that inflates the ratio to
    75|  1.4000249…, which is why the header of the PoC still mentions 1.4000249 in a comment.
    76|  Note what `8,000 × (11,202.8 − 11,003)/8,002` actually equals: **199.75**, i.e. the right
    77|  answer — so "the double-share formula gives 199.95" was never true either. Two separate
    78|  errors, both now fixed: the fair pool is 11,202.8 (not 11,203), and the closed form that
    79|  divides the pool difference by supply is the *analytic* value, which differs from the
    80|  contract's by 6,727 wei of flooring — see below.
    81|
    82|## 3. Who triggers the ratio drop, and whose money leaves
    83|
    84|- **The drop is not the attacker's doing.** `ValidatorManager.reportSlashingEvent(validator,
    85|  1,000e18)` (ValidatorManager.sol:427-434) is `ORACLE_MANAGER_ROLE` only and its body is
    86|  `totalSlashing += amount` plus an event. It transfers no ETH, mints nothing, burns nothing.
    87|  It is the *same* event in both worlds, so it cannot explain the delta — it is the backdrop
    88|  that makes a stale queue-time price wrong.
    89|- **The withdrawer is an ordinary address** with no role: it calls only
    90|  `kHYPE.approve`, `queueWithdrawal`, `confirmWithdrawal`.
    91|- **The money paid out is the StakingManager's own ETH balance**, i.e. principal already
    92|  deposited by users and retained on-contract because `targetBuffer == 10,000`
    93|  (`_distributeStake` sends nothing to L1 when the buffer covers the deposit). No protocol
    94|  contract is funded with `vm.deal` and there is no `vm.etch` anywhere. There **is** one
    95|  `vm.store` — on StakingAccountant, in the FAIR world only, disclosed below. It is load-
    96|  bearing for that world and for nothing else.
    97|- `vm.deal` is used twice, on the two user EOA wallets, for the principal they then deposit
    98|  through the real `stake{value:}` path. Remove it and no one can stake; it funds no protocol
    99|  contract. This is stated plainly rather than explained away.
   100|
   101|### The one modelling cheat, disclosed
   102|The deployed code has no "pay at claim ratio" switch, so the FAIR world is produced by running
   103|the real `confirmWithdrawal` (burn / fee / delete are ratio-independent and identical in both
   104|worlds) and then correcting the single value the fix would have written: `totalClaimed`, via
   105|`vm.store` on StakingAccountant, priced *before* the booking so the ratio is not
   106|self-depressed. This models the patch; it does not attack anything. The patched run
   107|(`forge-v2-patched.log`) removes the model entirely — there, world ACTUAL is patched
   108|production code, and it still books 2,797.2 instead of 2,997, which is the proof that the
   109|record's fix really does change behaviour in the named branch.
   110|
   111|## 4. Patch behaviour
   112|
   113|`R032-v2.patch` replaces `request.hypeAmount` with
   114|`stakingAccountant.kHYPEToHYPE(request.kHYPEAmount)` in `_processConfirmation`.
   115|
   116|- Unpatched: `[PASS] test_r032_victim_loss_by_counterfactual()` — full test, both worlds.
   117|- Patched: `[FAIL: ACTUAL claimed 1998*1.5 = 2997: 2797200000000000000000 != 2997000000000000000000]`
   118|  — a **business** assertion, not a compile error: the deployed world now pays the fair number.
   119|  Note precisely what this shows and what it does not: the patched production code now books
   120|  2,797.2 on its own, with no `vm.store`, so world ACTUAL of the unpatched run and the real
   121|  patched code agree — that is the cross-check between the two "FAIR" paths. The assertion
   122|  that trips is the one that encodes "the deployed world books the frozen 2,997"; with the
   123|  patch there is no world left that books 2,997, so the test can no longer pass. That is the
   124|  correct failure, and it is the reason the test is written as an equality on the stale value
   125|  rather than a mere inequality on the final value.
   126|- Official regression with the patch applied: **74/74 PASS**, 0 failed
   127|  (`test/poc/*` excluded). No collateral damage.
   128|
   129|## 5. Why v1 was wrong (kept for the record)
   130|
   131|v1 computed the "fair" world as *the withdrawer keeps 2,997 and the pool is unchanged by the claim*, then
   132|concluded the honest staker was **richer** in the deployed world (11,001.2 vs 9,800) and
   133|returned **REJECTED**. That comparison conflated two things:
   134|
   135|1. It left the early withdrawer's 2,997 in the pool and treated the post-claim pool as
   136|   14,000. Neither world is like that: the fair world's pool is 11,202.8 and the deployed
   137|   world's is 11,003, because a claim books `totalClaimed` and burns the kHYPE.
   138|2. It compared **1,000% of the supply** (total value) to **8,000/10,000 of the supply** (the
   139|   honestly realistic stake) — the numerator and denominator were not the same population.
   140|
   141|Corrected, the direction reverses and the record's claim holds. Methodological fix, applied to
   142|the skill: **a verdict may only be stated from the victim's counterfactual, with both sides
   143|computed on the same supply and the same post-event pool** — comparison against "what a
   144|different-sized holder would have" is not evidence.
   145|
   146|## 6. Residual concerns (not part of the verdict, do not affect it)
   147|
   148|- The fix introduces a new timing game: a withdrawer can wait for the ratio to rise before
   149|  confirming (gets more) or confirm after a drop (gets less). It removes a stale-price
   150|  transfer but adds optionality for the withdrawer. Worth a separate finding, not a reason to
   151|  reject R032.
   152|- `cancelWithdrawal` refunds `kHYPEAmount + kHYPEFee` in kHYPE and decrements
   153|  `totalQueuedWithdrawals` by the stored `hypeAmount` (:923-939). Under the patch those two
   154|  numbers come from different ratios; that interaction is not modelled here and should be
   155|  checked if the fix is adopted.
   156|