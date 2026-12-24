# AuditLab

**AI-Powered EVM & DeFi Security Research Platform**

`Multi-Agent Smart Contract Auditing · Automated PoC Verification · Fuzz Testing`

Maintained by [@SangJieGe](https://github.com/SangJieGe). Built on top of selected skills from [pashov/skills](https://github.com/pashov/skills) (MIT) — see [Upstream Acknowledgements](#upstream-acknowledgements).

---

## 1. Project Introduction

AuditLab is a set of AI coding-agent skills plus the audit runs produced with them. It is not a
hosted service and not a formal audit. What it does today: take a Solidity codebase, run a
parallel multi-agent audit over it, then try to **prove** each finding by writing a Foundry
proof-of-concept that exploits the unpatched code and stops working on a minimal patch.

The problem it attacks is the one that makes AI audit output hard to use: a report full of
claims you still have to verify by hand. Every claimed finding in our pipeline has to survive a
run of real code — `forge test` — before it counts as `CONFIRMED`. If the exploit does not
execute, or the patch does not flip it, the claim is downgraded to `NOT CONFIRMED` and the reason
is recorded.

What is implemented today (each item verified against the files in this repo):

- **Multi-agent smart contract auditing** — 12 specialist agents inherited from upstream, plus a
  13th (`quantity-conservation`) added here = 13 agents per pass, run in parallel over one source
  bundle and assembled into one report (`solidity-auditor/`).
- **Solidity vulnerability analysis** — per-agent bug classification, `FINDING` vs `LEAD`
  separation, attack-path fields required for every `FINDING`.
- **Foundry PoC generation and execution** — the `verifier/` skill turns one finding into a
  runnable PoC, runs it against the unpatched tree, then re-runs the identical assertions after a
  minimal patch (`verifier/`).
- **Patch-flip verification** — a finding is only `CONFIRMED` when the same assertions fail on
  the patched tree. PoC + patch + raw `forge` output are kept as evidence.
- **Automated fuzz suite generation** — stateful Echidna/Medusa suites, Foundry harness and
  reproduction tests for Foundry or Hardhat projects (`fizz/`).
- **Protocol surface analysis** — entry points, permissions, call chains, invariants and test
  gaps, as a pre-audit briefing (`x-ray/`).
- **Rule-based breadth scan** — a pinned Slither pass before the audit, detector inventory mapped
  to SWC ids and hand-deduped against the report (`static-scan/`).
- **DeFi protocol review** — the runs in `reports/` target staking, vault and lending
  protocols; the pipeline is not specific to any one of them.

Not implemented yet — see [Roadmap](#5-roadmap). There is **no** autonomous planner, no protocol
graph, no autonomous exploitation loop, and no self-directed research today. Do not read the
roadmap as a description of current capability.

## 2. Core Capabilities

### Currently implemented

| Skill | What it actually does | Status |
| --- | --- | --- |
| **Solidity Auditor** (`solidity-auditor/`) | 13 specialist agents audit in parallel (12 upstream + `quantity-conservation` added here); findings are deduplicated and assembled; each item is classified `FINDING` or `LEAD` and carries an attack path | inherited from upstream, extended here |
| **Verifier** (`verifier/`) | One finding → Foundry PoC → exploit on unpatched code → minimal patch → identical assertions must flip. Verdict `CONFIRMED` / `NOT CONFIRMED` with a reason code | **this repo's own addition** |
| **X-Ray** (`x-ray/`) | Pre-audit report: entry points, access levels and call chains, invariants, test gaps, git-weighted attack surface | inherited from upstream |
| **Fizz** (`fizz/`) | Generates a stateful fuzz suite: Echidna/Medusa config, handlers, properties, and a Foundry repro for each violation | inherited from upstream |
| **Static Scan** (`static-scan/`) | Breadth-first pass **before** the audit: pinned Slither 0.11.6, offline, read-only. Detector inventory mapped to SWC ids, then hand-deduped against the audit report (`covered` / `slither-only`) | **this repo's own addition** |

### Verifier in more detail

The verifier is the part we own. Its rules, not just its prompts:

- **No privileged attacker.** If the exploit only works because the attacker holds a role, it is
  not a vulnerability.
- **No fabricated preconditions.** `vm.store` and `vm.load`-based state rewriting, `vm.etch` over
  a protocol contract, and minting tokens the protocol is supposed to mint are forbidden. `vm.etch`
  is allowed for one narrow case only: a hardcoded third-party dependency address that has no
  code in a `--network none` sandbox — with bytecode provenance and a runtime-measured hash
  recorded in the test. Attacker starting capital is funded with `vm.deal(attacker, X)` and the
  amount must be justified in writing.
- **Impact must be asserted exactly.** `assertGt(x, 0)` is rejected; the number has to be derived
  from source and the derivation written in the test.
- **The patch must flip it.** Same test file, same assertions, one character unchanged.
- **An adversarial reviewer** re-checks the PoC for cheating and logic holes, and must
  recompute the numbers independently.
- **Negative tests exist.** A claim that is not real must not confirm (`reports/phase2-verifier/poc-negative/`).

### Planned, not built

An autonomous planner, a protocol asset graph, dynamic attack-hypothesis generation, an autonomous
PoC loop, and stateful invariant exploration as an automated pipeline. See [Roadmap](#5-roadmap).

## 3. Architecture

```mermaid
flowchart TD
    X["X-Ray<br/>entry points · invariants · threat model"] --> A
    A["Multi-Agent Auditor<br/>13 specialist agents in parallel"] --> ASM["Finding Assembly<br/>dedup · FINDING / LEAD · attack path"]
    ASM --> V["Verifier<br/>Foundry PoC"]
    V --> PF["Patch Flip<br/>same assertions must fail on the patch"]
    PF --> R["Security Report<br/>verdict + reason code + evidence"]
    ASM -.-> F["Fuzz Testing<br/>Fizz · Echidna / Medusa"]
    F -.-> R

    subgraph planned["Planned — not implemented"]
      P1["Autonomous Planner"] --> P2["Protocol Asset Graph"]
      P2 --> P3["Exploration Graph"]
      P3 --> P4["Attack Hypothesis Generation"]
      P4 --> P5["Autonomous PoC Loop"]
    end

    style planned stroke-dasharray: 5 5
```

Solid lines are wired today. The fuzz branch exists as a standalone skill and a generated suite;
it is not yet automatically triggered by the audit pipeline. The dashed block is the roadmap only.

## 4. Benchmark & Research

These are the runs kept in `reports/`. They are experiments, not a product benchmark, and they are
reported the way they came out.

Method in one line: the model is given a code tree and the skill prompts; for "blind" runs the
answer set was not opened until the report was written.

| Run | Target | What the numbers say | Blinding |
| --- | --- | --- | --- |
| [phase1-kinetiq](reports/phase1-kinetiq/) | kinetiq vault, `scabench` curated dataset | **0/8 High+Medium recovered** (0/3 High, 0/5 Medium); 3/17 Low matched, 5 partial, 9 missed. Round 2 fixed a silent-drop assembly bug (all 125 raw records now accounted for) and showed the next failure: 2 correctly-stated records (H-02, M-02) were killed by the judging gate | **not blind** — answer set was used to score this one (dev set) |
| [phase2-verifier](reports/phase2-verifier/) | findings from phase 1 | R016 `CONFIRMED` (missing `whenWithdrawalNotPaused`). R032: the record's own arithmetic is **wrong**; the narrower mechanism it pointed at is real and confirmed after two patches. 4/4 negative tests pass (a non-bug must not confirm) | n/a — verification of existing findings |
| [phase3-liquidron](reports/phase3-liquidron/) | code4rena 2025-01 liquid-ron | 12 agents → 130 raw records (40 FINDING / 90 LEAD) → 8 report items → verifier: 4 `CONFIRMED`, 1 `REVIEW-INCOMPLETE` (blocked, reviewer budget exceeded), 1 `REFUTED`, 2 not verified | blind — answer set not read |
| [blindtest-iqai](reports/blindtest-iqai/) | code4rena iq-ai 2025-03 | 21 report findings, 8 sent to the verifier: **0 `CONFIRMED`**. 5 `NOT CONFIRMED` (with reason codes), 3 `NOT VERIFIABLE AS WRITTEN`. The top-confidence finding (90) was refuted on its own arithmetic | blind — answer set not read |
| [phase4-blind-lambowin](reports/phase4-blind-lambowin/) | code4rena lambowin 2024-12 | 7 report items, **2 `CONFIRMED`** by PoC + patch flip (A2 `cashIn` mints `msg.value` instead of `amount`; A9 pool debt locks all pool vETH transfers). Additional items marked static-confirmed (code read only, no PoC) and one retraction (A24). One test needs a mainnet fork and could not run offline | blind — answer set not read |
| [phase4-blind-monetrix](reports/phase4-blind-monetrix/) | code4rena 2026-04 monetrix | 12 agents → 31 FINDING + 73 LEAD = 104 raw → 4 standalone report items. **Against the official result set (0 High / 1 Medium M-01 / 7 Low): 0/8 fully matched.** M-01 was never raised by any agent (viewpoint gap), 2 Low were dropped at the judging gate (LEAD-DROP), 1 partial. Separately the verifier confirmed one of its own items (B10) by PoC + patch flip | blind — answer set read only afterwards, for [MISS-ANALYSIS.md](reports/phase4-blind-monetrix/MISS-ANALYSIS.md) |
| [phase4-blind-loopfi](reports/phase4-blind-loopfi/) | code4rena 2024-10 loopfi | 13/13 agents completed: **27 FINDING + 83 LEAD = 110 raw blocks**; 2 agents (07/08) timed out at 600s and were re-run. Only `AGENT-13-STATS.md` + the 5 raw batch files are in this repo — **no assembled report, no verifier pass**. Coverage was time-boxed (~8 min per agent) | blind — answer set quarantined outside the worktree |
| [phase5-static-scan](reports/phase5-static-scan/) | re-run of phase3 liquid-ron, **Slither only, no LLM** | 110 detector results / 17 detector types; **0 of the 4 CONFIRMED High findings** seen (expected — logic bugs). 1 real candidate miss (`unchecked-transfer` on `redeem:372`), 1 same-line overlap with LEAD A1-06 (different claim), top signal `reentrancy-eth` is a false positive on a `value: 0` probe; **84/110** results are naming/optimization noise | deterministic tool — no blinding applicable |

**Read this before quoting any number:**

- `CONFIRMED` means "proven on this tree, under these rules". `LEAD` is a trail, not a bug. The
  two are never merged.
- Static analysis that was not PoC'd is labelled static, not confirmed.
- phase1 is a **development set**: the answer set was consulted to score it. Monetrix has a
  published miss-analysis (0/8 against the official result set, kept as it is). The other blind
  runs (phase3, iqai, lambowin, loopfi) have **no** published scoring number in this repo — the
  answer comparison for them is not here, and we are not going to invent a hit rate.
- phase1's 0/8 is a miss rate on one vault, not an accuracy figure. No recall or precision claim
  is made anywhere in this repo.
- Known limitations: the phase3/blindtest runs used the **12-agent** skill (the 13th agent was
  added after them, commit `abaa2b0`); verifier retry limit 3; the reviewer budget is 15 tool
  calls (one item was blocked by it — see phase3); the monetrix run used a hyper-evm simulator
  instead of mainnet fork, so a system address had to be `vm.etch`ed (disclosed with a
  runtime-measured bytecode hash in its verification record); no fork mode or RPC was used.
  A per-run list of misses and retractions is in each report; the phase1 comparison names every
  missed item.
- Nothing here is a commercial audit engagement and no customer result is claimed.

## 5. Roadmap

| Milestone | Scope | Status |
| --- | --- | --- |
| **M1** | Autonomous Planner & Worker Orchestration | Planned |
| **M2** | Protocol Asset Graph & Audit Exploration Graph | Planned |
| **M3** | Dynamic Attack Hypothesis Generation | Planned |
| **M4** | Automated PoC and Verification Loop | In Progress — the verifier exists; automatic loop does not |
| **M5** | Stateful Fuzzing & Invariant Exploration | Planned — fuzz suite generation exists, automated exploration loop does not |
| **M6** | Autonomous EVM Security Research Platform | Planned |

Everything except M4/M5 as noted is **Planned**. Nothing above M4 is implemented.

## 6. Installation & Usage

The skills are directory-per-skill prompt packs: put a skill directory where your agent looks up
skills. In Claude Code that is `~/.claude/skills/<name>/`; the prompts also work in other
agent runtimes that read a `SKILL.md` (Claude Code, Cursor, Codex, GitHub Copilot, Windsurf).

```bash
git clone https://github.com/SangJieGe/audit-lab.git
cd audit-lab/skills
cp -r solidity-auditor x-ray fizz verifier static-scan ~/.claude/skills/
```

Then, in a session on the target repo:

```
run an x-ray on the codebase
run solidity auditor on the codebase
verify this finding
run fizz on the codebase
run static-scan on the codebase
```

Prompts are unchanged; the skills do not need the URL.

Notes that came out of actually running this:

- `solidity-auditor` asks the runtime for 13 parallel agents. Where the runtime caps concurrency
  below that (e.g. 3 at a time), run the agents in batches and assemble with the skill's own
  `references/assemble.sh` — that is how `reports/phase4-blind-loopfi` was run (5 batches).
- `verifier` expects a Foundry repo with a usable test base. It runs `forge test`; keep the
  patched/unpatched comparison on two real code trees, not one.
- Other runtimes: the skills were written for Claude Code / Cursor (`SKILL.md` frontmatter). They
  also load in any agent that reads `SKILL.md`; on runtimes with a different skill convention
  you may have to paste the prompt body instead of relying on auto-discovery. That is a
  per-runtime step we did not test for every host.
- The pinned toolchain (`forge` 1.10.1, `solc` 0.8.26) and the offline sandbox image recipe are in
  [`VERSIONS.md`](VERSIONS.md), [`env/setup.sh.md`](env/setup.sh.md) and
  [`foundry-image/`](foundry-image/). Audits were run offline with `--network none`.
- `PROGRESS.md` is the working log of the audit phases (written in Chinese; it is a log, not docs).

## 7. Upstream Acknowledgements

AuditLab builds upon and extends selected open-source components from Pashov Audit Group's skills
repository: **<https://github.com/pashov/skills>** (MIT, Copyright (c) 2024 AI Skills Contributors).

The upstream baseline and the exact division of inherited vs. modified vs. new work is in
[`UPSTREAM.md`](UPSTREAM.md). In short: `solidity-auditor`, `x-ray` and `fizz` come from upstream;
`verifier`, `static-scan` and everything under `reports/` are this repo's own work.

Questions about the upstream skills themselves belong to [pashov/skills](https://github.com/pashov/skills) — this repository does not speak for that project.

## 8. Maintainer & License

- Maintainer: [SangJieGe](https://github.com/SangJieGe)
- License: [MIT](LICENSE) — upstream copyright notice kept as-is
- Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md) · Security reports: [SECURITY.md](SECURITY.md)
