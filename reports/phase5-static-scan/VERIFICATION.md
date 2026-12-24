# Phase 5 — static-scan verification (Slither vs solidity-auditor)

Target: **liquid-ron** (`work/liq/repo`, the same pinned source as
`reports/phase3-liquidron`), because a deep report already exists for it and is
the only honest way to measure what a rule-based pass adds.

- `slither-analyzer` 0.11.6 · 102 detectors · offline (`--network none`-equivalent:
  slither called with an already-built `out/`, no network access needed)
- target: 28 contracts, 110 detector results, 17 detector types
- raw: `raw/slither.json` (verbatim), `raw/slither.log`
- rendered: `findings.md`

No source file was modified (`sha256sum` of `src/**/*.sol` before and after are
identical — checked, see `SOURCE-HASHES.md`).

## Result

| metric | value |
|---|---|
| Slither results | **110**, 17 detector types |
| distinct detector types that map to a SWC id | 6 (of 17) |
| Slither hits that correspond to a **CONFIRMED** phase-3 report finding | **0 of 4** |
| full detector-level overlap with a phase-3 item (any class) | **1** — LEAD A1-06, same line, different claim → not merged |
| detector types flagged `SLITHER-ONLY` worth an auditor look | **3** (`unchecked-transfer`, `missing-zero-check`, `events-maths`) |
| detector types flagged `FALSE POSITIVE` after reading the code | **3** (`reentrancy-eth`, `arbitrary-send-eth`, `arbitrary-send-erc20`) |
| implementation noise (naming / optimize / info) | 84 of 110 |

**Headline: breadth it has, depth it does not.** The four CONFIRMED High findings
(A2-01 `onlyOperator` inverted, A5-03, A6-01, A8-04) are all one-of-a-kind logic
errors that no detector could see. Slither found none of them, and would not be
expected to.

## What Slither caught that the report did not

Three hits are worth a second look by the auditor. None is a finding yet.

1. **`reentrancy-eth` — `LiquidRon.requestWithdrawal` (src/LiquidRon.sol:348-357)**
   via `_checkUserCanReceiveRon(msg.sender)` at :352 → `address(_user).call{value: 0}()`
   at :430. The detector is technically right that an external call happens before
   `request.shares += _shares` (:353). But the call sends **value 0** (a
   receive-check probe), and the state written afterwards is `request.shares` in
   `withdrawalRequestsPerEpoch[epoch][msg.sender]` — re-entering from the probe
   would only re-enter the same function with the same caller. `value: 0`
   means a re-entry is not paid for. **Read verdict: false positive as a fund
   loss, real as a code smell** (a call-before-write ordering on a state slot).
   The phase-3 report has three reentrancy LEADS (A3-11, A4-04, A4-12) and none
   is this one — it looks at the value-bearing calls, not at the probe.

2. **`arbitrary-send-eth` — `_checkUserCanReceiveRon` (:429) and
   `_depositRONTo` (RonHelper.sol:30).**
   The :429 hit is the same `value: 0` call (no ether is sent — Slither classifies
   any `.call{value:}` as a send).
   The `RonHelper.sol:30` hit is `IWRON(wron).deposit{value: amount}()` — the
   value goes to the WRON contract, not to a user. **Both false positives**;
   Slither has no notion that `wron` is a fixed trusted address.
   Not in the report because the report read the code and knew `wron` is trusted.

3. **`unchecked-transfer` + `arbitrary-send-erc20` — `LiquidRon.redeem`
   (src/LiquidRon.sol:362-375)** at :372
   `IERC20(asset()).transferFrom(escrow, address(this), assets)`.
   `unchecked-transfer` is **real**: the return value of `transferFrom` is
   discarded. `arbitrary-send-erc20` is the same line read as "arbitrary sender",
   which is wrong here — the sender is the fixed `escrow`.
   The report has **no item on this line**; its closest is LEAD A10-05 (escrow
   double-spend), which is about *whose* balance is spent, not about the ignored
   return. This is the cleanest genuine miss in the set: `asset()` is WRON (an
   in-scope ERC20), `transferFrom` returns `false` on failure in some token
   implementations, and a silent failure here means a user marks the epoch
   redeemed and gets nothing. **Worth a real look.**

4. **`missing-zero-check` — 6 hits** (constructor `_roninStaking`, `_wron`,
   `_feeRecipient`; `updateFeeRecipient`; `LiquidProxy` ctor). Straight from the
   report's blind spot: phase-3 has **zero** zero-address items. The report may
   have judged them Low by design — but they were never written down. Not
   silently agree; note that the audit pass did not record the absent guard.

5. **`events-maths` — `setOperatorFee` (:110)** writes `operatorFee` (:112) with
   no event. Real, informational. Not in the report.

## What the report had that Slither structurally cannot see

 | report item | why Slither is blind |
|---|---|
| A2-01 `onlyOperator` uses `||` | inverted boolean in an access rule — no detector models "this logic does the opposite" |
| A5-03 finalise pricing on illiquid assets | cross-contract accounting (Ronin staking reads) |
| A6-01 withdraw/redeem price vs assets held | economic invariant |
| A8-04 fee counted in `totalAssets` | double-claim of the same asset across roles |
| LEADS A1-06, A10-05, A11-02, A12-02 | economic / share-supply reasoning |

That is the falsifiable version of the claim in `static-scan/SKILL.md`: a clean
Slither run proves nothing about this class of bug.

## Overlap: exactly one

**LEAD A1-06** (undelegateAmount / reward-truncation) cites the same variable as
Slither's `uninitialized-local` at `src/LiquidProxy.sol:85` — `totalUndelegated`.
Two different facts: the LEAD is about *value* deposited vs *rewards* left behind;
Slither is about the variable being declared without an initializer. **Do not
merge them.** Mark the row `same-line, different claim` in a dedup pass.

Everything else in the 110 results is either `covered` (no match) or noise.

## The noise floor (measured, so the next person can ignore it)

| detector | hits | why it is noise |
|---|---|---|
| `naming-convention` | 43 | `_params` in mixedCase — style only |
| `calls-loop` | 25 | 6 distinct loops, Slither emits once per variable — informational |
| `immutable-states` | 6 | `roninStaking`, `vault`, `escrow`, `wron` could be `immutable` |
| `costly-loop` | 4 | same loops as `calls-loop` |
| `low-level-calls` | 2 | the two `.call{value:}` sites already listed |
| `reentrancy-events` | 5 | events after an external call — no loss |
| `reentrancy-benign` | 3 | same family |
| `unused-return` | 2 | `IERC20.approve(...)` return ignored in two constructors |
| `erc20-interface` | 1 | `IWRON` interface mismatch (test-mock interface) |
| `missing-inheritance` | 1 | `Escrow` does not `inherit IVault` (same file) |

**84 of 110** results are the three buckets above. A triager who reads the
summary table needs to know this before opening the file.

## Method (so this is repeatable)

```bash
# 1. offline scan of the pinned source (no network)
STATIC_SCAN_PYTHONPATH=<bundle> bash static-scan/scripts/run_slither.sh \
    work/liq/repo reports/phase5-static-scan/raw
# 2. render
python3 static-scan/scripts/render_findings.py \
    reports/phase5-static-scan/raw/slither.json \
    reports/phase5-static-scan/findings.md
# 3. compare against reports/phase3-liquidron/report.md by hand (this file)
```

`run_slither.sh` runs `forge build` itself when needed (the slither Foundry
adapter does), which leaves `out/`/`cache/` in the *copy* it is given — the target
here was already a throwaway copy, and `src/**/*.sol` hashes were compared before
and after to prove nothing in `src/` changed.

## Verdict on this skill

Pass for its stated purpose (breadth): it produces a complete, deterministic
detector inventory of the target in one offline pass, and it surfaced one real
miss (`unchecked-transfer` on `redeem`, A1-06's same-line neighbour, and the
zero-check gap) that the LLM pass did not write down. It is **not** an audit: 0/4
confirmed High findings, and the top signal in its output (`reentrancy-eth`) is a
false positive on a `value: 0` probe. Keep it as pass 0 before `solidity-auditor`;
never as a substitute.
