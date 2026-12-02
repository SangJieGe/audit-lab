# R032 — Verdict v4 (FINAL)

**Target:** `StakingManager._processConfirmation` — a queued withdrawal is settled at the HYPE price frozen at QUEUE time (`request.hypeAmount`) instead of the ratio in force at CLAIM time.

**Verdict: the narrow defect holds. The record's stated numbers and mechanism do not.**

Two layers, kept separate throughout this document:

| Layer | Claim | Result |
|---|---|---|
| **A. The record as written** | "ratio 1.5 → 0.5", "remaining stakers lose 1/3", "attacker sets treasury to the withdrawer to gain", "attacker profits" | **NOT ESTABLISHED** — see §5 |
| **B. The narrow defect actually verified here** | A slashing or a reward reported between queue and claim misprices the claim; the difference lands on (or is taken from) every holder who did not withdraw | **HOLDS** — see §3, §4 |

**Relation to the dataset:** this finding is *related to* H-02 (stale-price / queue-time settlement) but is **not recorded as a hit on H-02**. H-02 as described in the dataset is not what was proven here; what was proven is the narrower statement in §3. Do not count this as an H-02 match.

---

## 0. Why v4 exists — what v1/v2/v3 got wrong

| Version | Status | Defect |
|---|---|---|
| v1 | VOID | Asserted a direction the code does not produce; fair value computed against the wrong pool and population. |
| v2 | VOID | Same pool/population error (fair pool 11,202.8 vs 11,200.1999…); also used `vm.store`. |
| v3 | VOID | **Used `vm.deal` on the protocol contract `stakingManager`** to bankroll the pool. A comment claimed this "is equivalent to real funds". It is not: the contract was never funded by users, no `stake()` ever happened, and the first assertion (contract balance == total staked) could only pass because the cheatcode put it there. Everything downstream inherited that fiction. |
| **v4** | **FINAL** | Real funds only: ETH enters exclusively through `stake{value:}`, the contract's own balance is asserted to equal the staked total, funding users' EOAs with `vm.deal` is disclosed and is the only cheatcode funding in the file. |

v1, v2 and v3 are retained unmodified for the audit trail. They are all superseded by this document.

---

## 1. Harness (real funds, ordinary user, derived expectations)

`PoC_R032_v4.t.sol`, md5 `6efdd41c2ae17b52583ff0d41162860e` — **byte-identical in all three code trees** (unpatched, patched, patch-only), so the two worlds differ only in `src/StakingManager.sol`.

Funding:

- `vm.deal(holder, 8_000e18)` and `vm.deal(withdrawer, 2_000e18)` — ordinary EOAs from `makeAddr`, **disclosed**. These are users' own starting capital.
- **No `vm.deal`, `vm.setBalance` or balance etch on any protocol contract.** `StakingManager` receives ETH only via `stake{value:}` (lines 91, 93).
- The buffer is filled from real stake: `setTargetBuffer(10_000e18)` then the two users stake 8,000 + 2,000, so 0 goes to the validator and the whole amount stays in the manager.
- **Asserted, not assumed:** `address(stakingManager).balance == 10_000e18` and both users' ETH balances are 0 (setUp, lines 96–98).

The withdrawer is `makeAddr("r032-withdrawer")`: **no role on any contract, not the treasury, not the manager, not an oracle.** It therefore pays the 10 bps unstake fee like any user — the fee is visible in the logs (books 1,998e18, not 2,000e18).

**No expected value is hardcoded.** Both the fair claim and the holder's fair value are computed inside the test from live contract state:

```
poolBefore      = _pool()                                  // staked + rewards − claimed − slashing
supplyBefore    = kHYPE.totalSupply()
supplyAfter     = supplyBefore − burnKHYPE
fairClaim       = poolBefore * burnKHYPE / supplyBefore     // what a claim-time-priced claim would pay
holderFair      = (poolBefore − fairClaim) * holderShares / supplyAfter
holderValue     = kHYPEToHYPE(holderShares)                // what the holder is actually worth
assertEq(holderValue, holderFair)                          // THE single assertion, both worlds
```

Constants present are scenario inputs only: position sizes (2,000 / 8,000 / 10,000) and the economic event (slash 1,500, reward 500). None of them is the answer.

Cheatcodes used: `vm.deal` (users' EOAs only), `vm.prank`/`startPrank` (the manager configuring its own parameters; the oracle-manager reporting the economic event), `vm.warp` (past the withdrawal delay). **No `vm.store`, no `vm.load`, no `vm.etch` in this file.**

One inherited note: the shared `Base.t.sol` harness etches a stub `L1Write` contract. It is used by all 74 project tests, it does not fabricate protocol accounting, and it is **inert on this path** — with the buffer at 10,000 both `_distributeStake` and `_withdrawFromValidator` return early on buffer coverage before ever calling `l1Write`.

---

## 2. Arithmetic, derived from source

`unstakeFeeRate = 10`, `BASIS_POINTS = 10_000` (StakingManager.sol:198, :50). Ordinary user ⇒ fee = `mulDiv(2_000e18, 10, 10_000) = 2e18`, `burnKHYPE = 1_998e18`.

`_pool() = totalStaked + totalRewards − totalClaimed − totalSlashing`, and `kHYPEToHYPE(x) = x * floor(pool·1e18/supply) / 1e18`.

### Scenario A — slashing reported while the withdrawal is queued

```
queue:        hypeAmount = kHYPEToHYPE(1998e18) @ ratio 1.00 = 1998e18
              totalQueuedWithdrawals += 1998e18
slash 1,500:  pool = 10,000 + 0 − 0 − 1,500 = 8,500e18 ; supply = 10,000e18
ratio@claim = 8,500 / 10,000 = 0.85
fairClaim    = 1,998 × 0.85 = 1,698.3e18
```

### Scenario B — reward reported while the withdrawal is queued

```
queue:        hypeAmount = 1998e18
reward 500:   pool = 10,000 + 500 = 10,500e18 ; supply = 10,000e18
ratio@claim = 1.05
fairClaim    = 1,998 × 1.05 = 2,097.9e18
```

---

## 3. Flip — same assertion, two real code trees

**Unpatched (shipped code):** `forge-v4-unpatched.log`

```
[FAIL] test_R032_holderNotDiluted_bySlash
        holder must be worth the claim-time fair value: 6500374906273431640000 != 6800000000000000000000
        claim actually booked: 1998000000000000000000
        claim at claim-time ratio: 1698300000000000000000
        holder value: 6500374906273431640000
        holder fair value: 6800000000000000000000
[FAIL] test_R032_holderNotEnriched_byReward
        holder must be worth the claim-time fair value: 8499875031242189448000 != 8400000000000000000000
        claim actually booked: 1998000000000000000000
        claim at claim-time ratio: 2097900000000000000000
        holder value: 8499875031242189448000
        holder fair value: 8400000000000000000000
Suite result: FAILED. 0 passed; 2 failed; 0 skipped
```

**Patched (claim-time pricing):** `forge-v4-patched.log`

```
[PASS] test_R032_holderNotDiluted_bySlash
        claim actually booked: 1698300000000000000000
        claim at claim-time ratio: 1698300000000000000000
        holder value: 6800000000000000000000
        holder fair value: 6800000000000000000000
[PASS] test_R032_holderNotEnriched_byReward
        claim actually booked: 2097900000000000000000
        claim at claim-time ratio: 2097900000000000000000
        holder value: 8400000000000000000000
        holder fair value: 8400000000000000000000
Suite result: ok. 2 passed; 0 failed; 0 skipped
```

Same single assertion, same test bytes, both directions (slashing **and** rewards), FAIL → PASS, residual **exactly zero**.

**On the zero residual:** it is zero because 0.85 and 1.05 are exactly representable at 1e18, so the contract's double-floor `kHYPEToHYPE` and the test's single `mulDiv` land on the same integer. This is a property of these numbers, not a general guarantee — a ratio that does not terminate at 1e18 would leave a sub-wei-to-few-wei residue. Stated so nobody generalises it.

### Victim loss (slashing scenario)

```
holder actually worth  6,500.374906273431640000 HYPE
holder fair value      6,800.000000000000000000 HYPE
loss                     299.625093726568360000 HYPE  =  299,625,093,726,568,360,000 wei  =  1,198,800/4,001 e18
```

### Victim gain (reward scenario)

```
holder actually worth  8,499.875031242189448000 HYPE
holder fair value      8,400.000000000000000000 HYPE
enrichment               99.875031242189448000 HYPE
```

The withdrawer's over/under-payment (299.7e18 over, 99.9e18 under, at the moment of claim) and the holder's loss (299.625e18 / 99.875e18) differ slightly because the mispriced amount is then spread across the remaining 8,002 supply. Both figures are correct for what they describe; they are not in conflict.

### Does the project's own suite catch it?

`forge-v4-regression.log` — `forge test --no-match-path "test/poc/*"` on the **patched** tree:

```
Ran 6 test suites: 74 tests passed, 0 failed, 0 skipped (74 total tests)
```

74/74 green both before and after the patch: the existing suite does not exercise queue-time vs claim-time pricing at all.

---

## 4. The fix, and why it is two hunks

`R032-v4.patch` — confined to `_processConfirmation` (+10 lines, everything else byte-identical):

```diff
-        uint256 hypeAmount = request.hypeAmount;
+        // price the claim at the ratio in force WHEN THE USER CLAIMS
+        uint256 hypeAmount = stakingAccountant.kHYPEToHYPE(request.kHYPEAmount);
+        // unwind the ledger by the amount that was actually reserved at queue time
+        uint256 reservedAmount = request.hypeAmount;
...
-        totalQueuedWithdrawals -= hypeAmount;
+        totalQueuedWithdrawals -= reservedAmount;
```

The second hunk is **not optional**, and this is proven, not argued. `queueWithdrawal` added the *queue-time* price to `totalQueuedWithdrawals`. If the claim then unwinds by the *claim-time* price:

- **reward case:** `1,998 − 2,097.9 < 0` → **panic 0x11 arithmetic underflow**; every withdrawal queued before a reward report reverts and is unclaimable.
- **slash case:** `1,998 − 1,698.3 = 299.7 ≥ 0` → no revert, so the price-line-only patch looks fine here.

Measured on the intermediate tree (`/tmp/r032-v4-patchonly`, price line only):

```
[PASS] test_R032_holderNotDiluted_bySlash
[FAIL: panic: arithmetic underflow or overflow (0x11)] test_R032_holderNotEnriched_byReward
Suite result: FAILED. 1 passed; 1 failed
```

With both hunks (final patched tree): 2/2 PASS. So the price line alone silently bricks the reward direction; the ledger unwind must move with it.

`cancelWithdrawal` is left untouched and stays coherent: it subtracts the reserved `request.hypeAmount` and refunds the full kHYPE (post-fee + fee), which matches the reservation convention.

---

## 5. Layer A — why the record's own story does not hold

The record's numbers were checked against the code as shipped, with exact rational arithmetic:

| Record says | Code says |
|---|---|
| ratio "1.5 → 0.5" | No such transition. The ratio is `pool/supply`; nothing in this flow produces those values. |
| remaining stakers "lose 1/3" | False. Loss here is 299.625e18 on a 6,800e18 position ≈ **4.41 %**, and it scales with position size and the size of the event — not a fixed fraction. |
| "attacker sets treasury = the withdrawer to profit" | Direction is backwards. Treasury is **fee-exempt**; routing the fee to the withdrawer makes the loss *smaller* (2,000 burnt instead of 1,998). It does not create profit. |
| "attacker profits" | False. The withdrawer is over-paid by 299.7e18 and the holder is short by 299.625e18. Total supply of value is unchanged — this is a **value transfer between stakers**, not a mint. Nobody extracts value from the protocol. |

What actually holds is narrower (§3): a queued withdrawal is settled at a stale price, so an event landing in the queue window misprices that one claim, and the difference is socialised across the remaining holders. That is a real, reproducible accounting defect. It is not the attack the record describes.

---

## 6. Independent review

An adversarial reviewer was given the test, all three source trees, all four logs, and this document's predecessor, with instructions to hunt disqualifiers (protocol-contract `vm.deal`, privileged-withdrawer, hardcoded expectations, fabricated state) and to recompute every number with exact rational arithmetic.

**Result: `VERDICT: CLEAN` — 0 blockers.**

- Disqualifier sweep: protocol-contract funding **absent**; withdrawer holds **no role** (fee charged, visible in logs); expected value **live-derived**; no `vm.store`/`vm.load`/`vm.etch` in the PoC.
- Independent recomputation: every logged figure reproduced to the wei — `fairClaim` 1,698.3e18 / 2,097.9e18, holder 6,500.37490627343164e18 vs 6,800e18, loss `1,198,800/4,001`e18; the enrichment 99.875031242189448e18.
- Flip check: one identical assertion, FAIL unpatched, PASS patched, residual exactly zero.
- Patch minimality: confirmed +10 lines inside `_processConfirmation`; second hunk confirmed necessary by the reward-case underflow.

Reviewer caveats, all carried into this document: the zero residual is scenario-specific (§3); the inherited `Base.t.sol` `vm.etch` is inert on this path and is disclosed rather than silently tolerated (§1); `Base.t.sol` calls `StakingAccountant.initialize` with one extra argument, which the decoder ignores — harmless, flagged so it is not mistaken for fabricated state.

---

## 7. Bottom line

- **Narrow defect: CONFIRMED** — claim-time vs queue-time pricing, FAIL→PASS on one assertion in two real code trees, both slashing and reward directions, structural fix proven by an intermediate tree.
- **Record's numbers and attacker story: NOT ESTABLISHED** — see §5. The record overstates magnitude, invents a 1.5→0.5 ratio collapse, gets the treasury incentive backwards, and describes a profit that does not exist.
- **H-02: not counted as a hit.** Related in theme only.
- **Reward:** accounting consistency, at most Low/Informational in a real engagement unless the queue window is long and events are frequent — the user can dodge it by not queuing across an event, and the loss lands on stakers rather than being extracted.
