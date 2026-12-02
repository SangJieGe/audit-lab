# Verifier pass — liquid-ron @ e4b0b7c256

All 8 verifier slots used. Each has: unpatched run (must fail) -> minimal patch -> same test file
re-run (must pass), then an independent adversarial review subagent (max 15 tool calls).

| id | severity | confidence | verdict | reviewer |
|----|----------|-----------|---------|----------|
| A2-01 | Critical | 96 | CONFIRMED | clean, independent |
| A5-03 | High | 88 | CONFIRMED | clean, independent |
| A6-01 | High | 86 | CONFIRMED | clean after strengthening assertion to "victim is paid" |
| A8-04 | High | 80 | CONFIRMED (High) | clean, independent |
| A3-04 | Medium | 84 | CONFIRMED (Medium/Low) | clean; needs an operator harvest to book the fee |
| A10-05 | High | 84 | NOT VERIFIED | plain sequential exits work; no failing case |
| A10-06 | High | 82 | REFUTED | escrow WRON == 0; deposit() flushes to the vault in-tx |
| A4-06 | Medium | 78 | NOT VERIFIED | stray RON is stranded, price-neutral (delta 0) |

## Per-item evidence

### A2-01 CONFIRMED — Critical
onlyOperator is `if (msg.sender != owner() || operator[msg.sender]) revert`. The `||` means ANY
caller who is an operator reverts, so every operator-role call (harvest/finalise/delegate/
undelegate/redelegate) is dead; only the owner can act.
PoC: operator calls harvest -> reverts ErrInvalidOperator (FAIL). Patch `|| operator[sender]` ->
`&& !operator[sender]` -> PASS. Same test file, md5 48b4e4a3..., both runs recompiled from a
fresh `out/`. Files: verify/test/poc/R_A2_01_PoC.t.sol, verify/poc/R_A2_01.patch.

### A5-03 CONFIRMED — High
finaliseRonRewardsForEpoch prices locked shares on (vault + staked + rewards) but transfers
from the vault's liquid WRON; when everything is staked, the transfer reverts and the epoch can
never be finalised (pending withdrawers stuck).
PoC: deposit, delegate all, requestWithdrawal, finalise -> reverts (FAIL). Patch: liquidate to
the vault before pricing -> PASS. verify/poc/R_A5_03.patch.

### A6-01 CONFIRMED — High
withdraw/redeem priced on staked+reward assets the vault does not hold -> a user's exit reverts.
Assertion strengthened (after reviewer feedback) to the real impact: "ALICE receives >= her
1000 RON". Patch: liquidate the position to the vault, then pay liquid -> PASS.
verify/poc/R_A6_01.patch.

### A8-04 CONFIRMED — High
operatorFeeAmount is not subtracted from totalAssets(); shareholders can redeem the fee AND the
fee recipient can withdraw it (over-claim by exactly operatorFeeAmount per harvest).
PoC: 30-day harvest; previewRedeem(totalSupply) exceeds (WRON+staked+rewards-fee) by exactly the
fee (unpatched FAIL; patched PASS). Patch: totalAssets() -= operatorFeeAmount (underflow-safe,
reviewer verified super.totalAssets() >= operatorFeeAmount at all times).
verify/poc/R_A8_04.patch.

### A3-04 CONFIRMED — Medium
Proxy harvest sweeps the ENTIRE native balance into the vault and books the 2.5% fee on it, so
any RON sitting in the proxy (anyone can send: open receive()) is (a) swept and (b) fee-charged.
PoC: stranger sends 500 RON, zero real rewards, harvest -> operatorFeeAmount == 12.5 RON on 500
non-reward RON (FAIL); patch measures the delta only -> 0 (PASS). Note: fee booking needs the
operator's routine harvest (reviewer downgrade to Low is defensible).
verify/poc/R_A3_04.patch.

### A10-05 NOT VERIFIED
Claim: one escrow holds new-deposit WRON and finalised-payout WRON, so one epoch's claim spends
another's backing. Could not build a failing case: exits are paid directly from the vault
(`_withdrawRONTo(receiver, assets)`), plain sequential deposits+exits all settle correctly.
verify/poc/R_A10_05_RECORD.txt.

### A10-06 REFUTED
Claim: deposits sit in escrow and are invisible to totalAssets. False in this repo:
`deposit{value}()` does `_depositRONTo(escrow, msg.value); Escrow.deposit(...)` and Escrow pushes
the WRON straight into the vault; measured escrow WRON == 0, vault assets == 2000, PPS stays 1.0,
previewRedeem(CAROL) == her 1000 RON. Immediate REJECT.
verify/poc/R_A10_06_RECORD.txt.

### A4-06 NOT VERIFIED
Claim: undelegate forwards the requested sum, not the received balance. The mismatch branch
cannot be reached (bulkUndelegate pays the requested amount back atomically); the stranding
branch is real but has no depositor impact (stray RON stays in the proxy, totalAssets never
counts it, holder price delta == 0). verify/poc/R_A4_06_RECORD.txt.

## Iron rules observed
- No vm.deal to protocol contracts as an attack vector (only mock-funding and a mock staking
  reserve, which is the harness the project itself ships).
- vm.warp used only to pass staking's own unbonding/reward timers, never to fabricate a bug.
- No victim-counterfactual "what if they were instant"; each assertion names the harmed actor.
- No real dual-tree comparison; the "patched" run is a local one-line fix applied to a copy, to
  prove the failing branch is the bug and not a harness artifact.
- Adversarial reviewer budget: A2-01 (9 calls), A6-01 (7), A5-03 (6), A3-04 (18), A8-04 (8).
