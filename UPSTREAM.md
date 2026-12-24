# UPSTREAM.md — what comes from where

AuditLab is a fork of [pashov/skills](https://github.com/pashov/skills). This file records the
provenance so nobody has to guess which lines are ours.

## Upstream repository

| | |
| --- | --- |
| Repository | <https://github.com/pashov/skills> |
| License | MIT — Copyright (c) 2024 AI Skills Contributors (see [`LICENSE`](LICENSE)) |
| Baseline commit used here | `eacfc09b365d2697b83355909d0300607e596ffc` (2026-10-21) |
| Git remote | this repo tracks it as `upstream`; `origin` is `SangJieGe/audit-lab` |
| Pulled in? | **partially.** Upstream has moved on since the baseline (upstream HEAD at the time of this rebrand: `e0a38a6`, 2026-12-22, 19 commits ahead). Those commits are **not** in this repo |

### How the baseline was verified

Not from a document — from git itself:

```
$ git merge-base main upstream/main
eacfc09b365d2697b83355909d0300607e596ffc
$ git rev-list --left-right --count upstream/main...main
19      34
$ git log --oneline eacfc09..main | wc -l
34
```

So the "based on eacfc09" claim in the docs is accurate for the *merge base*: there are 34
commits here on top of `eacfc09`, and none of the 19 commits upstream added after it.

## 1. Inherited from upstream — unmodified in behaviour

These directories are upstream code. The skill text is upstream's; we only changed things listed
in section 2, and small documentation links so that install instructions point at this repo.

| Path | Upstream version | Note |
| --- | --- | --- |
| `x-ray/` | v2.1 | `SKILL.md`, 4 scripts (`entry_points.py`, `analyze_git_security.py`, `generate_svg.py`, `enumerate.sh`), references — untouched by us |
| `fizz/` | v1 | agents, scripts (`run_echidna.js`, `run_medusa.js`, suite generators), templates — untouched by us |
| `static/` | — | GIF demos used by the skill READMEs — untouched |
| `solidity-auditor/` | v4.1 | upstream pipeline and 12 agent prompts, **extended here** — see section 2 (we added a 13th agent and updated every "12" to "13") |

Note on `solidity-auditor`'s agent count: upstream `eacfc09` ships **12** agents
(`access-control`, `asymmetry`, `boundary`, `economic-security`, `execution-trace`,
`first-principles`, `flow-gap`, `invariant`, `math-precision`, `numerical-gap`, `periphery`,
`trust-gap`) plus `shared-rules.md`. The current tree has **13**: `quantity-conservation` is ours
(commit `abaa2b0`), added after the loopfi blind run produced a miss it would have caught.

## 2. Based on upstream, modified / extended here

| Path | What changed | Why |
| --- | --- | --- |
| `solidity-auditor/references/hacking-agents/quantity-conservation-agent.md` | **new 13th agent role** (29 lines) — quantity conservation / accounting per unit | added after the loopfi blind run showed an accounting-class miss; commit `abaa2b0` |
| `solidity-auditor/SKILL.md` | 12 → 13 everywhere (agent count, bundle table, spawn/wait wording, prompt routing: agents 1–9 and 13 get the specialty prompt) | follow-through of the 13th agent |
| `solidity-auditor/references/agent-prompts.md` | 12 → 13 routing line | same |
| `solidity-auditor/references/dedup-and-assembly.md` | agent-count references | same |
| `solidity-auditor/references/report-formatting.md` | agent-count references | same |
| `README.md` | rewritten (this rebrand) | repo identity |
| `CLAUDE.md` | rewritten | repo structure tree now includes `verifier/` and `reports/` |
| `SECURITY.md` | reporting contact moved to this repo | it is our repo |
| `CODE_OF_CONDUCT.md` | one contact line | same |
| `CONTRIBUTING.md` | upstream PR route split out, upstream brand wording dropped | same |

Nothing else under `x-ray/`, `fizz/`, `static/` was changed.

Deliberately **left as upstream wrote it**: the version-check URL inside `x-ray/SKILL.md` and
`solidity-auditor/SKILL.md` still queries `raw.githubusercontent.com/pashov/skills/main/.../VERSION`.
That is on purpose — it is how a user learns upstream has a newer skill. It also means upstream's
skill READMEs (`x-ray/README.md`, `solidity-auditor/README.md`, `fizz/README.md`) still say
`Install https://github.com/pashov/skills/`; those are upstream documentation for upstream
skills and we did not rewrite them. Use the install line in the root `README.md` instead.

## 3. New in this repo — not from upstream

| Path | What it is |
| --- | --- |
| `verifier/` | **the main addition.** Skill `solidity-finding-verifier` (VERSION 1.0): one finding → Foundry PoC → run on unpatched tree → minimal patch → same assertions must fail. Verdict `CONFIRMED` / `NOT CONFIRMED` with reason codes, plus an adversarial reviewer pass and iron rules about cheatcodes |
| `static-scan/` | Slither 0.11.6 breadth pass that runs **before** the audit: offline, read-only, `slither.json` → `findings.md` with SWC ids, manual dedup against the audit report. Not an audit (phase 5: 0/4 CONFIRMED High seen) |
| `reports/` | the audit runs and their evidence: 8 directories covering kinetiq (phase 1, dev set), phase-2 verification, liquid-ron (phase 3), iq-ai, lambowin, monetrix, loopfi (phase 4 blind runs), phase5-static-scan (Slither on liquid-ron). Each has raw output, dedup maps, reports, PoCs, patches, verification records |
| `foundry-image/` | `Dockerfile` + `build.sh` for the offline audit sandbox (`audit-foundry:1.10.1`, `--network none`) |
| `env/setup.sh.md` | environment setup script and the offline-run rules |
| `PROGRESS.md` | working log of the audit phases (Chinese). Log, not documentation |
| `VERSIONS.md` | pinned toolchain and hashes — partly upstream, partly ours; it records the baseline commit |
| `UPSTREAM.md` | this file |

## 4. Files whose origin is not fully confirmed

`UNCONFIRMED` — do not cite these as original work:

- `.github/` (`ISSUE_TEMPLATE/bug_report.md`, `ISSUE_TEMPLATE/feature_request.md`,
  `pull_request_template.md`, `workflows/version-bump.yml`): all four files exist in upstream
  `eacfc09` at the same paths. Only `workflows/version-bump.yml` was touched here
  (`2cae672`, +11/−1, semver `X.Y` arithmetic fix) — the other three have no diff against
  `eacfc09`, so they are upstream as-is.
- `.gitignore`: present in `eacfc09` with no diff → upstream.

Everything under `reports/` and `verifier/` — plus the 13th agent in section 2 — is absent from
`eacfc09` and was added by this repo.

## 5. License and attribution status

- `LICENSE` is the upstream MIT text, **unchanged**. The copyright line
  "Copyright (c) 2024 AI Skills Contributors" is preserved.
- `VERSIONS.md` records the upstream repo and baseline commit.
- Upstream attribution lives at the bottom of the root `README.md`
  ([Upstream Acknowledgements](README.md#7-upstream-acknowledgements)) and in this file — not in
  the page title, and not as a fake "official Pashov repo" framing.
- No upstream contributor names, copyright statements or license text were removed by the
  rebrand.
