# CLAUDE.md

Instructions for Claude when contributing to this repository.

## What This Repo Is

A library of Claude AI skills for Solidity security work. Each skill is a focused, self-contained capability for Claude Code in VS Code and Cursor.

Built on top of [pashov/skills](https://github.com/pashov/skills) (MIT). `fizz`, `solidity-auditor`, and `x-ray` are upstream skills; `verifier` and `static-scan` are this repo's own additions. Upstream attribution lives in `README.md` and `LICENSE` — keep it when editing.

## Structure

```
verifier/            # Turn an audit finding into a runnable Foundry PoC (this repo's addition)
static-scan/         # Slither breadth pass before the audit, SWC-mapped (this repo's addition)
solidity-auditor/    # Security review of Solidity changes while you develop (upstream)
x-ray/               # Pre-audit scan: threat model, invariants, entry points (upstream)
fizz/                # Echidna/Medusa fuzz suite generator (upstream)
reports/             # Audit runs produced with these skills
PROGRESS.md          # Working log for the audit phases
VERSIONS.md          # Pinned toolchain and hashes
CLAUDE.md            # This file (read by Claude Code)
```

## Rules

- One skill, one purpose.
- No fabricated examples - outputs must reflect real model responses.
- No secrets, API keys, or personal data.
- Findings are not "CONFIRMED" without a PoC that runs — see `verifier/SKILL.md`.
- `static-scan` is breadth, not an audit: a clean Slither run proves nothing on its
  own, and a Slither hit is a candidate until the auditor looks at it.
