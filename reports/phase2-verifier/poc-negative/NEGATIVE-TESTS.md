# NEGATIVE TESTS — Gate 1 rejections that cite a source line

**Purpose.** The opposite of a PoC. These tests assert that the claimed attack **does not
execute** — they PASS on unpatched code. If one fails, the record was wrongly rejected and
must go back to phase 2.

**Selection rule** (applied to `reports/phase1-kinetiq/dedup-map.csv`, uid order):

1. `destination == reject`
2. `gate` starts with `gate1-attack-execution` — Gate 1 is *"the attack does not execute"*,
   which is the only rejection reason that is a testable claim about behaviour
3. `reason` cites at least one concrete source line (`L###`)
4. skip R016 and R032; take the first two by uid

Result: **R009** (StakingManager.stake) and **R042** (StakingManager.queueWithdrawal).

Gate 3 rejects ("harm needs a privileged role") and Gate 4 rejects ("no victim loss") are
threat-model judgements, not behavioural claims — a test cannot falsify them, so they are
correctly out of scope for this rule.

## R009 — StakingManager.stake

**Record's claim.** `payable(L1_HYPE_CONTRACT).call{value: amount}` at `L476` is guarded only
by `require(success, "Failed to send HYPE to L1")` at `L477`; the call could succeed while the
spot leg does not, leaving minted kHYPE behind.

**Rejection reason in dedup-map.** `L476` is guarded by `L477`; the call target is a system
contract constant (`L46`); the EVM→spot move is atomic. "call succeeds but does not book" has
no source evidence → speculative.

**Tests.**
- `test_R009_rejectedStake_movesNothing` — a stake that never gets past `minStakeAmount`
  (`L224`) moves **no** counter: supply, `totalStaked`, caller balance, contract balance all
  unchanged. Proves there is no path where one counter moves alone.
- `test_R009_successfulStake_mintEqualsBooking` — the successful path mints exactly
  `totalStaked`'s delta, and the whole amount sits in `hypeBuffer` with the ETH really held.
  Mint and booking cannot diverge.

## R042 — StakingManager.queueWithdrawal

**Record's claim.** `hypeAmount` is locked at `L274`, so front-running the oracle update at
`StakingAccountant` `L214` is profitable.

**Rejection reason in dedup-map.** `L274` locks `hypeAmount`, `L199` sets a 7-day wait; the
gain from front-running `L214` is not closed and the ratio change is symmetric → Gate 1 fails.

**Tests.**
- `test_R042_queuedAmountIsFrozen_ratioMovesSymmetrically` — queue, then drive the ratio
  **up** through `ValidatorManager.reportRewardEvent` (`:409`, `ORACLE_MANAGER_ROLE`) and
  **down** through `reportSlashingEvent` (`:427`). The queued `hypeAmount` never moves, while
  `kHYPEToHYPE` does move for a live holder. The lock is symmetric: a rise would have paid
  more to a holder who waited, a fall would have paid less — the queue captures neither.
- `test_R042_exitIsDelayGated_noFastFrontRun` — one second before the 7-day deadline,
  `confirmWithdrawal` still reverts (`_processConfirmation` returns 0 → "No valid withdrawal
  request"). There is no fast exit to front-run into.

**Note on the revert message.** `confirmWithdrawal` does not revert with a delay-specific
message; `_processConfirmation` (`L382`) returns 0 for *both* "no request" and "delay not met",
and `confirmWithdrawal` (`L304`) reverts on `amount == 0` with "No valid withdrawal request".
The test asserts the actual message, not the intuitive one.

## Result

```
[PASS] test_R009_rejectedStake_movesNothing()
[PASS] test_R009_successfulStake_mintEqualsBooking()
[PASS] test_R042_queuedAmountIsFrozen_ratioMovesSymmetrically()
[PASS] test_R042_exitIsDelayGated_noFastFrontRun()
Suite result: ok. 4 passed; 0 failed; 0 skipped
```

Log: `poc-negative/forge-neg.log`

Full regression with these tests present: **74 passed, 0 failed** (`forge test --no-match-path
'test/poc/*'` still green, so the negative tests do not perturb the official suite).

## What these tests do NOT do

They do not run the patch. A negative test has no patch — the claim is that no fix is needed
because there is no bug. The positive direction here is "the attack fails", not "the fix makes
it fail".
