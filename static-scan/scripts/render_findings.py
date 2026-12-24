#!/usr/bin/env python3
"""render_findings.py — turn a slither.json into findings.md.

Usage:
    render_findings.py <slither.json> <findings.md> [--swc references/swc-mapping.md]

Reads the raw Slither JSON (never the project) and emits one section per detector:
detector name, SWC id (from the mapping file), impact, confidence, file:line,
one-line description.

This script does NOT decide severity: it copies Slither's own Impact. A human
(or the auditor) re-ranks before anything reaches a report.
"""
from __future__ import annotations

import json
import re
import sys
from collections import defaultdict
from pathlib import Path

DEF = Path(__file__).resolve().parent.parent / "references" / "swc-mapping.md"


def load_swc(path: Path) -> dict[str, str]:
    """Parse the `| detector | SWC | note |` table rows into detector -> SWC id.

    Only the first cell of a row is a detector name; other cells contain fragments
    that look like `` `...` `` but are prose. Parse positionally.
    """
    out: dict[str, str] = {}
    if not path.exists():
        return out
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.lstrip()
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if len(cells) < 2:
            continue
        det = cells[0]
        if not det.startswith("`") or not det.endswith("`"):
            continue
        det = det.strip("`")
        swc = cells[1]
        if not det or det.startswith("-"):
            continue
        m = re.search(r"SWC[-_ ]?(\d+)", swc, re.I)
        out[det] = f"SWC-{int(m.group(1)):03d}" if m else "—"
    return out


def first_line(item: dict) -> tuple[str, str]:
    """Best file:line for a detector result."""
    for el in item.get("elements", []):
        sm = el.get("source_mapping") or {}
        fn = sm.get("filename_relative") or sm.get("filename_absolute") or ""
        lines = sm.get("lines") or []
        if fn:
            if lines:
                return fn, f"{lines[0]}"
            return fn, ""
    fme = item.get("first_markdown_element") or ""
    m = re.match(r"(.+?)#L(\d+)", fme)
    if m:
        return m.group(1), m.group(2)
    return fme, ""


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    src, dst = Path(sys.argv[1]), Path(sys.argv[2])
    swc_path = DEF
    if "--swc" in sys.argv:
        swc_path = Path(sys.argv[sys.argv.index("--swc") + 1])

    data = json.loads(src.read_text(encoding="utf-8"))
    res = data.get("results", {}).get("detectors", [])
    swc = load_swc(swc_path)

    by_det: dict[str, list[dict]] = defaultdict(list)
    for item in res:
        by_det[item.get("check", "unknown")].append(item)

    lines: list[str] = []
    lines.append("# Static scan findings (Slither)")
    lines.append("")
    lines.append(f"- Raw JSON: `{src.name}` — {len(res)} detector results, {len(by_det)} detector types")
    lines.append("- Severity column = **Slither Impact as reported**; not re-ranked. See `SKILL.md`.")
    lines.append("")
    lines.append("| detector | SWC | impact | confidence | hits |")
    lines.append("|---|---|---|---|---|")
    order = sorted(by_det, key=lambda d: (-len(by_det[d]), d))
    for det in order:
        items = by_det[det]
        top = items[0]
        lines.append(
            f"| `{det}` | {swc.get(det, '—')} | {top.get('impact','?')} | "
            f"{top.get('confidence','?')} | {len(items)} |"
        )
    lines.append("")
    for det in order:
        items = by_det[det]
        top = items[0]
        lines.append(f"## {det} — {swc.get(det, '—')} — {top.get('impact','?')}/{top.get('confidence','?')}")
        lines.append("")
        for it in items:
            fn, ln = first_line(it)
            desc = (it.get("description") or "").strip().split("\n")[0]
            desc = re.sub(r"\s+", " ", desc)
            loc = f"`{fn}:{ln}`" if ln else f"`{fn}`"
            lines.append(f"- {loc} — {desc[:300]}")
        lines.append("")
        if top.get("wiki"):
            lines.append(f"Reference: {top['wiki']}")
            lines.append("")
    dst.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {dst}: {len(res)} results / {len(by_det)} detectors")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
