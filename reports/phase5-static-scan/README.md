# Phase 5 — static-scan

`static-scan/` is the Slither pass: a breadth-first, rule-based sweep that runs
**before** the deep audit. It is not an audit and does not replace one.

This directory holds the first run of it, on **liquid-ron**, the same pinned
source as `phase3-liquidron` — chosen because a deep report already exists for
it, which is the only way to measure what the static pass adds.

| file | what it is |
|---|---|
| `raw/slither.json` | raw Slither 0.11.6 JSON (110 results, 17 detector types) |
| `raw/slither.log` | the run's own log (build + detector warnings) |
| `findings.md` | rendered: detector / SWC / impact / confidence / file:line |
| `VERIFICATION.md` | Slither vs the phase-3 report — coverage, one overlap, the noise floor |
| `SOURCE-HASHES.md` | sha256 of the 10 source files, before and after the scan |

## Short answer

- **0 of 4** CONFIRMED High findings in `phase3-liquidron/report.md` were seen by
  Slither — expected, they are all logic/economic bugs a detector cannot model.
- **1 real candidate miss**: `unchecked-transfer` on `LiquidRon.redeem:372`
  (`IERC20(asset()).transferFrom(...)` return value ignored). The report has no
  item on that line.
- **1 same-line overlap, different claim**: `uninitialized-local` at
  `LiquidProxy.sol:85` vs LEAD A1-06. Do not merge.
- **Top signal is a false positive**: `reentrancy-eth` on `requestWithdrawal` is a
  `address(_user).call{value: 0}()` probe — no value to re-enter with.
- **84 of 110** results are naming / optimization / informational noise.

Full reasoning, per-finding, in `VERIFICATION.md`.

## Reproduce

```bash
STATIC_SCAN_PYTHONPATH=<slither bundle> bash static-scan/scripts/run_slither.sh \
    <throwaway copy of liquid-ron> reports/phase5-static-scan/raw
python3 static-scan/scripts/render_findings.py \
    reports/phase5-static-scan/raw/slither.json \
    reports/phase5-static-scan/findings.md
```

The comparison against `phase3-liquidron/report.md` is manual and stays manual
until it has been done on a second target — see `static-scan/SKILL.md`.
