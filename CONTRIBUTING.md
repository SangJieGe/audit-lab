# Contributing to audit-lab

## Pull Request Process

1. Fork the repo and create a branch from `main`.
2. Make your changes — skill prompts, verifier rules, report formatting, or documentation.
3. Ensure your branch is up to date with `main` before opening a PR.
4. Do not edit `VERSION` — it is bumped automatically on merge via CI.
5. Fill in the PR template.

### PR checklist

- [ ] No API keys, tokens, or sensitive data
- [ ] No fabricated examples — outputs must reflect real model responses
- [ ] Skill works with Claude Code CLI, VS Code, and Cursor

## What to Contribute

- **Skill prompts** — improve triage accuracy, reduce false positives, tighten output format.
- **Verifier rules** — the CONFIRMED / NOT CONFIRMED bar is defined in `verifier/SKILL.md`; changes there need a before/after PoC to show the rule change is sound.
- **Report formatting** — improve the output structure or fix template issues.
- **Bug fixes** — if a skill produces incorrect output, open an issue or PR with a fix.

## Reporting Bugs

Use the [Bug Report](.github/ISSUE_TEMPLATE/bug_report.md) issue template and include:

- Which skill is affected and how you invoked it.
- The model used (e.g. claude-sonnet-4-6).
- The input you gave and the output you got.
- What you expected instead.

## Upstream contributions

`fizz`, `solidity-auditor`, and `x-ray` come from [pashov/skills](https://github.com/pashov/skills) (MIT). Improvements that belong to those skills in general should go upstream as a PR there; changes that are specific to this repo's audit workflow (e.g. the `verifier` skill) belong here.
