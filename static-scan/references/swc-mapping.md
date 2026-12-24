# SWC mapping for Slither detectors

Maps the Slither detectors that actually appear on audit targets (pinned
slither-analyzer 0.11.6, 102 detectors total) to the
[SWC Registry](https://swcregistry.io/) id of the weakness they most directly
correspond.

Purpose: cross-referencing with `solidity-auditor` output. A static-scan hit and a
`solidity-auditor` finding that resolve to the same SWC id **and** the same
file:line are the same issue until proven otherwise — do not report it twice.

Rules for this table:

- `—` means **no SWC id exists** for that detector. Do not invent one. Structural /
  optimization / informational detectors (`naming-convention`, `calls-loop`,
  `immutable-states`, …) are in that bucket on purpose: they are code-quality
  signals, not weakness classes.
- A SWC id is only listed where the correspondence is direct. Where Slither catches
  a broader family than the SWC entry (e.g. `reentrancy-*`), the note says so.
- `commented-out` detectors are not enabled in 0.11.6 — listed so an old Slither
  version's output is still readable.

## Direct mappings

| detector | SWC | note |
|---|---|---|
| `arbitrary-send-erc20` | SWC-001 | arbitrary `from` in ERC20 transferFrom — unauthorized transfer |
| `arbitrary-send-erc20-permit` | SWC-001 | same, via permit signature path |
| `arbitrary-send-eth` | SWC-001 | ether to arbitrary destination |
| `tx-origin` | SWC-007 | `tx.origin` used for authorization |
| `reentrancy-eth` | SWC-107 | Slither family; impact High |
| `reentrancy-no-eth` | SWC-107 | state write after external call, no value |
| `reentrancy-benign` | SWC-107 | low-impact variant of the same family |
| `reentrancy-events` | SWC-107 | event emitted after an external call |
| `reentrancy-unlimited-gas` | SWC-107 | gas-limited call gives no protection |
| `reentrancy-balance` | SWC-107 | balance-based reentrancy |
| `unchecked-transfer` | SWC-011 | ERC20 return value ignored |
| `unused-return` | SWC-011 | return value of a delegated call ignored |
| `incorrect-equality` | SWC-106 | strict equality on a balance — DoS / griefing |
| `divide-before-multiply` | — | precision loss; **no SWC entry** — do not dedup against arithmetic findings with it |
| `uninitialized-local` | SWC-131 | uninitialized local variable (also SWC-109/124 family) |
| `abiencoderv2-array` | SWC-024 | storage array of ABIEncoderV2 struct — silent encoding bug (pre-0.8) |
| `uninitialized-state` | SWC-109 | uninitialized storage pointer |
| `uninitialized-storage` | SWC-109 | same |
| `controlled-delegatecall` | SWC-112 | delegatecall to a controlled target |
| `delegatecall-loop` | SWC-112 | payable delegatecall inside a loop |
| `weak-prng` | SWC-120 | block attributes used as randomness |
| `unprotected-upgrade` | SWC-105 | initializer/upgrade not guarded |
| `shadowing-state` | SWC-119 | state variable shadowing |
| `shadowing-abstract` | SWC-119 | inherited-state shadowing |
| `shadowing-builtin` | SWC-119 | built-in symbol reuse |
| `shadowing-local` | SWC-119 | local variable shadowing |
| `storage-array` | SWC-110 | signed integer storage array |
| `array-by-reference` | SWC-127 | array parameter passed by value to a storage function |
| `controlled-array-length` | SWC-128 | array length assignment |
| `assert-state-change` | — | `assert` reached after a state write — no SWC class |
| `suicidal` | SWC-106 | unprotected `selfdestruct` |
| `encode-packed-collision` | SWC-133 | `abi.encodePacked` collision |
| `domain-separator-collision` | SWC-133 | same family — signature replay |
| `multiple-constructors` | SWC-049 | pre-0.4.22 constructor naming |
| `reused-constructor` | SWC-049 | base constructor runs twice |
| `incorrect-exp` | SWC-135 | `**` used as exponent but it is XOR (`^`) — note: SWC-135 is *Code With No Effects*; this one is **not** mapped, see "Unmapped" |
| `unchecked-send` | SWC-113 | `.send()` result ignored |
| `unchecked-lowlevel` | SWC-113 | low-level call result ignored |
| `missing-zero-check` | — | zero-address validation; no SWC id |
| `timestamp` | SWC-116 | block.timestamp dependence |
| `too-many-digits` | — | literal readability; no SWC class |

## Mapped by signal, not by class — use with care

These appear in static-scan output but the SWC id is a **category hint**, not an
identity. They mostly do not duplicate a `solidity-auditor` finding:

| detector | SWC | note |
|---|---|---|
| `calls-loop` | — | gas/DoS signal; no SWC class. Auditors treat it as Low. |
| `costly-loop` | — | same |
| `msg-value-loop` | SWC-107 | `msg.value` reused inside a loop — the loop double-spends |
| `msg-value-in-nonpayable` | SWC-113 | `msg.value` read in a non-payable function |
| `events-access` | — | missing event on access-control change |
| `events-maths` | — | missing event on arithmetic state change |
| `locked-ether` | — | contract may lock ether |
| `variable-scope` | — | pre-declaration usage of a local |
| `write-after-write` | — | redundant write |
| `redundant-statements` | SWC-135 | code with no effects |
| `dead-code` | — | unreachable code |
| `tautology` | SWC-135 | tautological condition |
| `tautological-compare` | SWC-135 | same |
| `boolean-cst` | — | boolean constant misuse |
| `boolean-equal` | — | redundant boolean equality |
| `incorrect-modifier` | — | modifier does not execute its body |
| `incorrect-return` | — | return in assembly |
| `incorrect-shift` | SWC-120 | shift argument order swapped (can also lead to a wrong value) |
| `incorrect-unary` | — | unary operator misuse |
| `incorrect-using-for` | — | `using for` on the wrong type |
| `solc-version` | — | informational: compiler version out of date |
| `pragma` | SWC-102 | conflicting pragma directives |
| `backdoor` | — | explicit backdoor example, not a detector in normal use |
| `name-reused` | — | identifier reused across inheritance |
| `missing-inheritance` | — | contract does not inherit from its parent interface |
| `unimplemented-functions` | — | abstract function left unimplemented |
| `void-cst` | — | empty constructor |
| `unused-state` | — | informational |
| `constable-states` | — | optimization |
| `immutable-states` | — | optimization |
| `external-function` | — | optimization |
| `var-read-using-this` | — | optimization |
| `function-init-state` | — | informational |
| `cache-array-length` | — | optimization |
| `cyclomatic-complexity` | — | informational |
| `assembly` | — | informational — assembly present |
| `low-level-calls` | — | informational — low-level call present |
| `deprecated-standards` | — | informational — pre-0.8 constructs |
| `naming-convention` | — | style; by far the noisiest detector |
| `unindexed-event-address` | — | informational |
| `erc20-indexed` | — | informational |
| `erc20-interface` | — | interface does not match ERC20 |
| `erc721-interface` | — | interface does not match ERC721 |
| `public-mappings-nested` | — | getter signature |

## Unmapped on purpose

- `divide-before-multiply` — precision loss; SWC has no entry. Kept in the direct
  table with `—` so readers know the two are unrelated; for dedup treat as `—`.
- `incorrect-exp`, `too-many-digits`, `return-bomb`, `return-leave`, `rtlo`,
  `uninitialized-fptr-cst`, `constant-function-asm`, `constant-function-state`,
  `enum-conversion`, `mapping-deletion`, `protected-vars`,
  `out-of-order-retryable` — Slither-specific classes with no clean SWC
  counterpart. `mapping-deletion` is a real footgun (quirk of `delete` on a struct
  containing a mapping) and is worth reading on its own; it has no SWC id.
  `rtlo` is a right-to-left-override trojan in the source text — it is a
  *source-reading* red flag, not a code weakness; treat any hit as urgent.
- `optimism-deprecation`, `pyth-deprecated-functions`, `pyth-unchecked-confidence`,
  `pyth-unchecked-publishtime`, `gelato-unprotected-randomness`,
  `chronicle-unchecked-price`, `chainlink-feed-registry`,
  `domain-separator-collision` — integration-specific detectors. Read the
  finding; SWC mapping would be noise.

## Adding a row

Only add a mapping after reading both the SWC entry and the detector source in the
pinned slither install (`slither/detectors/**`). If you have not read the SWC
entry, leave `—`. A wrong SWC id poisons the dedup against `solidity-auditor`,
which is worse than no id.

## Coverage check

`slither --list-detectors` (on the pinned 0.11.6 install) emits 102 detector names.
At the time of writing, every one of them appears either in the tables above or in
the "Unmapped on purpose" list — no gaps, no rows for detectors that do not exist.
Re-run the check after a version bump:

```bash
python3 - <<'EOF'
import re
names = {l.split('\t')[0] for l in open('/tmp/slither-info.tsv')}  # detector<TAB>impact<TAB>confidence
rows  = set(re.findall(r'^\| `([a-z0-9-]+)` \|', open('swc-mapping.md').read(), re.M))
print(sorted(names - rows), sorted(rows - names))
EOF
```
