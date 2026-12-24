#!/usr/bin/env bash
# run_slither.sh — offline Slither pass for one audit target.
#
# Usage:
#   run_slither.sh <project-dir> <out-dir> [slither-pythonpath]
#
#   <project-dir>        a Foundry project root (must contain foundry.toml)
#   <out-dir>            where slither.json is written (never inside the project)
#   [slither-pythonpath] directory holding the pinned slither-analyzer install
#                        (default: $STATIC_SCAN_PYTHONPATH)
#
# Contract of this script:
#   * READ-ONLY on <project-dir>. Nothing is created, edited or deleted there by us.
#     (Slither itself may write cache/build output; the caller must run it against a
#     throwaway copy — see static-scan/SKILL.md "Isolation".)
#   * No network. Run inside `docker run --network none`.
#   * stdout: one JSON file path. stderr: slither's human log.
#   * exit 0 on a successful scan (even when findings exist); non-zero on tool failure.

set -euo pipefail

PROJ="${1:?usage: run_slither.sh <project-dir> <out-dir> [slither-pythonpath]}"
OUT="${2:?usage: run_slither.sh <project-dir> <out-dir> [slither-pythonpath]}"
SLITHER_PP="${3:-${STATIC_SCAN_PYTHONPATH:-}}"

if [ -z "$SLITHER_PP" ] || [ ! -d "$SLITHER_PP" ]; then
  echo "run_slither: slither-analyzer install not found." >&2
  echo "  set STATIC_SCAN_PYTHONPATH or pass it as arg 3 (see static-scan/README.md 'Install')." >&2
  exit 2
fi

command -v forge >/dev/null 2>&1 || { echo "run_slither: forge not on PATH" >&2; exit 2; }
[ -f "$PROJ/foundry.toml" ] || { echo "run_slither: $PROJ has no foundry.toml" >&2; exit 2; }

mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
JSON="$OUT/slither.json"
LOG="$OUT/slither.log"

# --disable-color      no ANSI escapes in the log
# --json "$JSON"       full machine-readable detector output (one file per run)
# --foundry-ignore-compile is NOT used: the project is expected to build offline
#   (`forge build --offline`). If the build fails, slither exits non-zero — report it,
#   do not fall back to a different compilers.
PYTHONPATH="$SLITHER_PP" "${PYTHON:-python3}" -m slither "$PROJ" \
    --json "$JSON" \
    --disable-color \
    --filter-paths "/(test|tests|lib|script|scripts|mocks|mock)/" \
    >"$LOG" 2>&1 || {
      rc=$?
      echo "run_slither: slither exited $rc — see $LOG" >&2
      tail -n 40 "$LOG" >&2
      exit "$rc"
    }

[ -s "$JSON" ] || { echo "run_slither: slither produced no JSON at $JSON" >&2; exit 3; }
echo "$JSON"
