# audit-lab — Solidity audit skills

AI-assisted Solidity security tooling. Built on top of [pashov/skills](https://github.com/pashov/skills) (MIT) with an added **verifier** skill that turns an audit finding into a runnable Foundry proof-of-concept.

## What's in here

Three skills come from the upstream library and are listed in [Upstream](#upstream) below: `solidity-auditor`, `x-ray`, `fizz`. This repo adds one skill of its own:

| Skill | Description |
| --- | --- |
| [verifier](verifier/) | Turn a single audit finding into a Foundry PoC, run `forge test`, then prove the same attack fails on a minimal patch — verdict `CONFIRMED` / `NOT CONFIRMED` |

Plus the audit runs produced with these skills under [`reports/`](reports/):

| Run | Notes |
| --- | --- |
| `phase1-kinetiq` | 12-agent baseline audit of the kinetiq vault (`scabench` curated dataset), compare against published findings |
| `phase2-verifier` | PoC verification of phase-1 findings; includes negative tests (must not confirm nonexistent bugs) |
| `phase3-liquidron` | Audit of code4rena liquid-ron, 5 PoC-verified findings |
| `blindtest-iqai` | Blind audit of iq-ai with no answers consulted |
| `phase4-blind-lambowin`, `phase4-blind-monetrix`, `phase4-blind-loopfi` | Blind audits; miss attribution vs. official findings |

## Quick start

```
Install https://github.com/SangJieGe/audit-lab/ and run an x-ray on the codebase
Install https://github.com/SangJieGe/audit-lab/ and run solidity auditor with all different agents possible on the codebase
Install https://github.com/SangJieGe/audit-lab/ and run verifier on this finding
```

Once installed, the prompts are the same without the URL:

```
run an x-ray on the codebase
run the solidity auditor with all the different agents possible on *specified files*
verify this finding
```

Requirements and pinned toolchain hashes (forge 1.10.1, solc 0.8.26, sandbox image) are in [`VERSIONS.md`](VERSIONS.md). `PROGRESS.md` is the working log for the audit phases.

## Supported AI Platforms

[![Claude Code](https://img.shields.io/badge/Claude_Code-F5E6D0?style=for-the-badge&logo=anthropic&logoColor=1a1a1a)](https://claude.ai/download)
[![Cursor](https://img.shields.io/badge/Cursor-000000?style=for-the-badge&logo=cursor&logoColor=white)](https://cursor.com)
[![Codex](https://img.shields.io/badge/Codex-000000?style=for-the-badge&logoColor=white)](https://openai.com/index/introducing-codex/)
[![GitHub Copilot](https://img.shields.io/badge/GitHub_Copilot-000000?style=for-the-badge&logo=githubcopilot&logoColor=white)](https://github.com/features/copilot)
[![Windsurf](https://img.shields.io/badge/Windsurf-0062FF?style=for-the-badge&logo=windsurf&logoColor=white)](https://www.windsurf.com/)

## Upstream

This repository is a superset of [pashov/skills](https://github.com/pashov/skills), pinned at commit `eacfc09` (2026-10-21). The original skills are Copyright (c) 2024 AI Skills Contributors and released under the [MIT License](LICENSE) — the original license and attribution are kept intact.

Inherited from upstream, unchanged in purpose:

| Skill | Description |
| --- | --- |
| [fizz](fizz/) | Generate a full Echidna/Medusa fuzz suite for any Foundry or Hardhat project |
| [solidity-auditor](solidity-auditor/) | Solidity AI security audit — 12+ specialist agents, dedup and assembly pipeline |
| [x-ray](x-ray/) | Pre-audit scan with threat model, invariants, entry points, and git analysis |

Upstream's own docs remain at [pashov/skills](https://github.com/pashov/skills) — for questions about `solidity-auditor`, `x-ray`, or `fizz` themselves, that repo and its maintainer (Pashov Audit Group) are the authoritative source. This fork does not speak for them.

## Contributing · Security · License

See [CONTRIBUTING.md](CONTRIBUTING.md) for the PR process, [SECURITY.md](SECURITY.md) to report a vulnerability, and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md). [MIT](LICENSE) © contributors.
