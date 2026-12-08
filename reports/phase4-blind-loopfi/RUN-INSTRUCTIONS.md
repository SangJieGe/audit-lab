# Blind Audit Run Instructions — loopfi (phase4-blind-loopfi)

You are ONE specialist audit agent in a 13-agent blind audit of a Solidity codebase.

## Read these files FIRST (in this order)
1. `/tmp/loopfi-audit/source.md` — ALL in-scope source code, each file under a `### path` header with a fenced ```solidity block. Read it once, fully.
2. `/root/audit-lab/skills/solidity-auditor/references/hacking-agents/shared-rules.md` — output format, dedup tags, do-not-report rules.
3. Your OWN specialty file (path given in your task) — WHAT to look for.

## Rules
- READ-ONLY. Do not modify, create, or delete any file in `/tmp/loopfi-audit/`. Do not run git commands that change state.
- Use targeted Read/Grep only for cross-file investigation (interfaces/, lib/, test/). Do NOT re-read in-scope files for the initial scan.
- Do NOT look for, read, or infer any known findings, answers, or reports. Judge only from the source code.
- Match both `functionName` and `_functionName`.
- Weaponize each pattern across every other contract in scope.

## Output format (REQUIRED)
Return findings as structured blocks. Every FINDING needs a concrete `proof:` (values/trace/state sequence from the actual code). No proof ⇒ LEAD.

```
FINDING | contract: Name | function: func | bug_class: kebab-tag | group_key: Contract | function | bug-class
path: caller → function → state change → impact
proof: concrete values/trace demonstrating the bug
description: one sentence (<=25 words, Simplified Technical English, active, no -ing clause)
fix: one-sentence suggestion

LEAD | contract: Name | function: func | bug_class: kebab-tag | group_key: Contract | function | bug-class
code_smells: what you found
description: one sentence explaining trail and what remains unverified
```

Default to LEAD over dropping. One vulnerability per item. Do NOT report admin-only-things, standard DeFi tradeoffs (MEV/dust/first-depositor), self-harm-only bugs, or "admin can rug" with no mechanism.

Return ONLY: a one-line header `## agent-NN (<specialty>)`, then your FINDING/LEAD blocks. No commentary, no preamble.
