# static-scan

Breadth-first, rule-based pass over a Solidity codebase — **Slither 0.11.6**,
pinned, offline. Runs *before* `solidity-auditor` and produces a detector
inventory the deep audit has to argue with.

## What it is not

It is not an audit. On `reports/phase5-static-scan` (liquid-ron, the held-out
target) it found **0 of the 4 CONFIRMED High findings**. Those are logic and
accounting errors no detector models. The value of this pass is breadth:
catching the boring, known weakness classes so the LLM pass does not have to.

## Layout

```text
static-scan/
├── SKILL.md                 what it does / when to run / output contract
├── VERSION                  0.11.6 (slither-analyzer)
├── scripts/
│   ├── run_slither.sh       offline run: slither --json + log, no source edits
│   └── render_findings.py   slither.json -> findings.md (SWC mapped)
└── references/
    └── swc-mapping.md       detector -> SWC Registry id, for the 102 detectors
```

## Run

```bash
STATIC_SCAN_PYTHONPATH=/path/to/slither-bundle \
  bash static-scan/scripts/run_slither.sh <project-dir> <out-dir>

python3 static-scan/scripts/render_findings.py <out-dir>/slither.json <out-dir>/findings.md
```

`run_slither.sh` does the Foundry build itself (`forge build`, then
`slither --json`), writes only into `<out-dir>`, and never edits the target's
`src/`. Check that with `sha256sum` before and after — see
`reports/phase5-static-scan/SOURCE-HASHES.md`.

No network is needed once the project is built: Slither reads the compiled
artifacts, it does not fetch anything.

## Output contract

`findings.md` is one section per detector, sorted by impact then confidence:

```text
## reentrancy-eth — SWC-107 — High/Medium
- `src/LiquidRon.sol:348` — Reentrancy in LiquidRon.requestWithdrawal(uint256) ...
```

Each bullet: `file:line` — detector's own one-line description. The raw JSON is
kept beside it (`slither.json`) and is the source of truth.

## Honest limits (measured, not assumed)

From `reports/phase5-static-scan/VERIFICATION.md`:

- **84 of 110** results are naming / optimization / informational noise.
- The highest-impact signal on that target (`reentrancy-eth`) was a **false
  positive** — a `call{value: 0}` receive-probe.
- It **did** surface two genuine gaps the deep report never wrote down
  (`unchecked-transfer` on `LiquidRon.redeem`, and six missing zero-checks).
- Dedup against a report is **manual**. `dedup-map.csv` in phase 5 is the
  hand-labelled result; there is no automatic matcher yet.
