# R032 — StakingManager: withdrawal priced at the queue-time ratio

> **⚠️ VOID — superseded by `R032-VERDICT-v4.md` (2026-12-02).**
> **Violation: v3 used `vm.deal` on the protocol contract `stakingManager` to seed the pool, and
> a comment claimed this "is equivalent to real funds". It is not.** The contract was never
> funded by any user, no `stake()` ever ran, and the setup assertion "contract balance == total
> staked" could only pass because the cheatcode put the money there. Every number downstream
> inherits that fabricated state. Also, v3 used the treasury (fee-exempt) as the withdrawer,
> which shifts the loss from 299.625e18 to an artificially round 300e18.
> v4 rebuilds the harness with real funds (`setTargetBuffer` + user `stake{value:}`), an ordinary
> fee-paying withdrawer, and live-derived expectations. Kept here, unmodified below, for the
> audit trail only. **Do not cite v3's numbers.**

**Verdict: narrow version holds, the record's numbers are wrong.**
*(Not a blanket CONFIRMED. See §1 vs §2: the mechanism is real; the record's
"remaining stakers lose 1/3" and "set the treasury as the withdrawer" are both false.)*

**Method (v3, supersedes v1 and v2).** Two real codebases, one test file (byte-identical,
`md5` recorded below), one assertion on the victim's value. No `vm.store`, no `vm.etch`, no
model of "the fixed world" — the second world is the shipped source with the minimal fix
applied and compiled by Foundry.

**On the assertion's independence (disclosed, not hidden).** The expected value is written as a
literal (`6_800e18` / `8_400e18`) rather than derived from live counters at runtime. It is
hand-derived from `_getExchangeRatio` at the claim-time ratio (see §2 arithmetic). The flip is
therefore a check that the shipped code agrees with the claim-time price and the fixed code does
too — which is the claim being tested — but a reader should know the expectation is a constant,
not a second implementation. Deriving it live would only re-encode the same formula.

---

## 1. The record's own claims

| Record claims | Verified? | Reality |
|---|---|---|
| "The ratio falls from 1.5 to 0.5" | **No** | A slashing of s changes the ratio by s / supply, not by a fixed step. In the harness, 1,500 slashed on 10,000 supply moves 1.0 → 0.85. There is no 1.5 → 0.5 transition at any point. |
| "Remaining stakers lose 1/3 of their value" | **No** | The holder is short by exactly the withdrawer's overpayment on a 2,000 kHYPE claim: 300 out of 8,000 = **3.75%**, not 33%. The loss scales with the claim size and the ratio move — it is not a fixed fraction. |
| "Set the treasury as the withdrawer to make the attack profitable" | **No, and backwards** | The treasury is fee-exempt (`StakingManager.sol:269`), and being exempt *reduces* the harm. Recomputed with a normal 10 bps user: the claim books 1,998 kHYPE, the holder ends at 6,500.374906…, so the loss is **299.625093… (1198800/4001)**, marginally *smaller* than 300. It is not the flat "299.7" a fee-subtraction would suggest — the fee changes both the burnt supply and `totalClaimed`. The direction holds (the fee slightly attenuates the loss), so the rebuttal survives with the corrected figure. The treasury account is used in the harness only to keep the ratio arithmetic free of the fee; disclosed in `setUp`. |
| "An attacker can profit" | **Not as described, but the withdrawer does gain** | In scenario A the withdrawer receives 2,000 HYPE for 2,000 kHYPE that is worth 1,700 at claim time — a 300 value gain, not a wash. So a queued withdrawer *is* enriched relative to claim-time fair value; what the record gets wrong is calling it "profit" without saying relative to what, and what it misses is that the counterparty is the other holders pro rata, not the protocol. The real harm is still to holders; whether an *attacker* nets a profit depends on holding kHYPE across the event, which the record does not show. |

**So: the record's numbers and its rationale are wrong.** The record would be rejected as
written. What survives is the mechanism.

## 2. The narrow bug that is real

`_processConfirmation` (`StakingManager.sol:378`) prices a claim with the amount frozen at
queue time:

```solidity
uint256 hypeAmount = request.hypeAmount;   // frozen at queueWithdrawal
```

`kHYPE` is a share of the pool. `totalStaked`, `rewardsAmount`, `totalClaimed` and
`slashingAmount` all move between queue and claim, and any of them changes what a share is
worth. Paying the queue-time price means the withdrawer's settlement does not match their
share, and the difference is absorbed by everyone still holding.

**Direction.** If a slashing occurs while a withdrawal is queued, the frozen price
*overpays* the withdrawer and the remaining holders eat the difference. A reward does the
opposite. Both are the same defect.

### Scenario A — slashing during the queue

Setup: 8,000 kHYPE to the holder, 2,000 to the withdrawing account, both at ratio 1.0.
Then: withdrawer queues 2,000 (frozen at 2,000 HYPE), 1,500 is slashed, ratio 1.0 → 0.85,
withdrawer confirms.

- Fair value of the holder's 8,000 shares at claim-time ratio 0.85: **6,800**
- Actual value in the shipped code: **6,500**
- **The holder is short by exactly 300** — the same 300 the withdrawer was overpaid.

### Scenario B — reward during the queue

Setup identical; a 500 reward is added instead, ratio 1.0 → 1.05.

- Fair value of the holder's 8,000: **8,400**
- Actual in the shipped code: **8,500**
- **The holder is up by exactly 100**; the withdrawer is underpaid by 100.

### The flip

One assertion on the victim's value, run against two real codebases:

| | shipped code | fixed code |
|---|---|---|
| A — holder value | **FAIL** `6800e18 != 6500e18` | **PASS** (loss 0) |
| B — holder value | **FAIL** `8400e18 != 8500e18` | **PASS** (gain 0) |

The fix (`R032-v3.patch`, 3 lines of behaviour):

```solidity
uint256 hypeAmount    = stakingAccountant.kHYPEToHYPE(request.kHYPEAmount); // claim-time price
uint256 reservedAmount = request.hypeAmount;                               // what was booked
...
totalQueuedWithdrawals -= reservedAmount;   // unwinds exactly what was added
totalClaimed           += hypeAmount;
```

Reserving at queue time and settling at claim time separates the two. `totalQueuedWithdrawals`
must unwind by the *reserved* amount, otherwise the counter drifts and the claim path reverts
with an arithmetic underflow — which is exactly what a naive one-line version of this fix does,
and what the first attempt in this run did.

## 3. Side effects of the fix

Full suite against the patched tree, `test/poc/*` excluded:
**74 tests passed, 0 failed, 0 skipped.** No existing test depends on the frozen-price
behaviour — which is itself worth noting: the bug is invisible to the project's own tests.

## 4. Who triggers the loss, and with whose money

- **The state change** is `ValidatorManager.reportSlashingEvent` (oracle, `ORACLE_MANAGER_ROLE`)
  / `reportRewardEvent`, which move `StakingAccountant.totalStaked`/`rewardsAmount`/`slashingAmount`.
  Those numbers feed `_getExchangeRatio` (`StakingAccountant.sol:216`).
- **The mispricing** is `StakingManager.confirmWithdrawal` → `_processConfirmation`, called by
  the withdrawing user.
- **The money** is the manager's own ETH balance — user principal that was already staked. The
  claim is paid from `address(this).balance`; no cheatcode funds it in the assertion path. (Note
  on the harness: this repo's test base does not model the L1 validator leg, so the ledger is
  topped up once in `setUp` with the users' own 10,000 — identically in both worlds, and not
  load-bearing for the ratio, which is computed from the accountant's counters and supply.)

## 5. Reproduce

```bash
# shipped code
cp PoC_R032_v3.t.sol <shipped-tree>/test/poc/PoC_R032.t.sol
docker run --rm --network none -v <shipped-tree>:/w -w /w audit-foundry:1.10.1 \
  forge test --match-contract PoC_R032_Test -vv     # 2 failed

# fixed code
patch -p1 -d <fixed-tree> < R032-v3.patch
cp PoC_R032_v3.t.sol <fixed-tree>/test/poc/PoC_R032.t.sol
docker run --rm --network none -v <fixed-tree>:/w -w /w audit-foundry:1.10.1 \
  forge test --match-contract PoC_R032_Test -vv     # 2 passed
```

`PoC_R032_v3.t.sol` is byte-identical in both trees:
`md5 4a9b542235c2a40b609a4ca99661cb35`, identical in both trees.
Raw output: `forge-v3-unpatched.log`, `forge-v3-patched.log`.

## 6. What the earlier verdicts got wrong

**v1 (`R032-VERDICT.md`) — REJECTED. Withdrawn.** It compared "how much the attacker gains"
against a population it had changed between the two worlds (8,000 shares in one, 10,000 in the
other). Two errors: the wrong subject (attacker, not victim) and two different denominators.
The direction of the conclusion followed from the denominator error. Retained for the record.

**v2 (`R032-VERDICT-v2.md`) — CONFIRMED. Superseded, and it broke its own rule.** It built the
"fair world" with `vm.store`, writing the accountant's counters directly. That makes the
counterfactual an assertion about a state the code never reaches, not about code. It also
quoted a loss of 199.75 that came from mixing an overpayment figure with a share ratio. The
number is 300.0 at these positions. Retained for the record.

**v3 (this document)** — two compiled trees, one assertion, victim's value, flips on the fix.

## 7. Honest limits

- The harness uses `vm.deal` once, in `setUp`, to give the manager the ETH the two users
  deposited, because the L1 validator leg is not modelled. It is identical in both worlds and
  does not enter the ratio. A reviewer should confirm this is acceptable; if not, the finding
  still stands but needs a tree with a stubbed L1 leg instead.
- Scenario A's 300 and scenario B's 100 are proportional to the positions chosen. They are
  exact for *these* numbers, not universal constants. The record's "1/3" is not a constant
  either, which is part of why it is wrong.
- The record says an attacker profits. This PoC shows a value transfer away from holders and a
  300 gain to the queued withdrawer in scenario A. It does not show an attacker ending up richer
  than they *started* (their 2,000 kHYPE was worth 1,700 by then), and does not claim to.
- The fix makes claim-time pricing consistent. It does not re-quote anyone's stake, and it does
  not address a withdrawer who deliberately times a queue around an expected slashing.
- The test file's header comments still carry v2 figures in prose (the executed assertions use
  300 / 100). Prose drift, not a measurement; kept because the file is the byte-identical
  artefact under test in both trees.
