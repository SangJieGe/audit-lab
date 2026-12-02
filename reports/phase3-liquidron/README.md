# Phase 3 — liquid-ron (final held-out test set)

Target: code-423n4/2025-01-liquid-ron @ e4b0b7c256bb2fe73b4a9c945415c3dcc935b61d
Scope: scope.txt (5 files / 1,545 LOC, sha256 in ENV-AND-HASHES.md)

**Answer-blind commitment:** this project's `vulnerabilities` fields in scabench
(curated-2025-08-18) were NOT read at any point. COMPARISON* files were not read.

Pipeline: 12 attack subagents (files-only tools, unmodified skill prompts) -> 130 raw records
(40 FINDING / 90 LEAD) -> dedup+judging per contract batch -> 8-item report -> verifier on 8
items (confidence/severity ranked) -> reports/VERIFICATION.md.

Artifacts: report.md, dedup-map.csv (130 rows, one destination each), VERIFICATION.md,
ENV-AND-HASHES.md.
