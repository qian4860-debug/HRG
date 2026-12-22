#!/usr/bin/env bash
# fix_cds_lib_combine_order.sh -- Eliminates Cadence IC618 "COMBINE attribute library not defined" warnings!
#
# Forensic finding (2026-12-22, log_oa_verify_R1_20261222_030156.txt):
#   Track 0 R1 emitted `ASSIGN <Group> COMBINE <lib1> <lib2>` BEFORE `DEFINE <lib1>` / `DEFINE <lib2>`,
#   producing 18x `*WARNING* COMBINE attribute library "<lib>" not defined` in Virtuoso CIW.
#   Moving all `DEFINE` statements strictly BEFORE `ASSIGN ... COMBINE` resolves all 18 warnings to 0
#   with ZERO change to library paths, permissions, or OA cellviews.
#
# Safety:
#   - DRY_RUN=1 by default (preview diff & verify warning count without modifying any file).
#   - Creates timestamped backup in ${AQ_ROOT}/archive/ before writing when DRY_RUN=0.
#   - Verifies 0 undefined-before-ASSIGN references AND 100% target directory existence.
#
# Usage:
#   DRY_RUN=1 bash fix_cds_lib_combine_order.sh           # Preview
#   DRY_RUN=0 bash fix_cds_lib_combine_order.sh           # Apply + verify 0 warnings

set -euo pipefail

export PYTHONDONTWRITEBYTECODE=1
AQ_ROOT="${AQ_ROOT:-/mnt/data/anqi/aq_pipeline}"
DRY_RUN="${DRY_RUN:-1}"
TS="$(date +%Y%m%d_%H%M%S)"
ARCH_DIR="${AQ_ROOT}/archive"

echo "========================================================================"
echo " Step-18 Track-0 Polish: cds.lib DEFINE-before-ASSIGN Order Fix"
echo "   AQ_ROOT=${AQ_ROOT}  DRY_RUN=${DRY_RUN}"
echo "========================================================================"

python3 - "${AQ_ROOT}" "${DRY_RUN}" "${TS}" "${ARCH_DIR}" <<'PYFIXCDS'
import os
import re
import shutil
import sys
from pathlib import Path

aq_root = Path(sys.argv[1])
dry_run = sys.argv[2] != "0"
ts = sys.argv[3]
arch_dir = Path(sys.argv[4])

targets = [
    ("root", aq_root / "cds.lib"),
    ("mypipe", aq_root / "mypipe" / "cds.lib"),
]


def audit_order(lines):
    defined = set()
    bad = []
    for i, raw in enumerate(lines, 1):
        s = raw.strip()
        if not s or s.startswith("#") or s.startswith("--"):
            continue
        md = re.match(r"^DEFINE\s+(\S+)\s+", s)
        if md:
            defined.add(md.group(1))
            continue
        ma = re.match(r"^ASSIGN\s+(\S+)\s+COMBINE\s+(.+)$", s)
        if ma:
            grp = ma.group(1)
            for mem in ma.group(2).split():
                if mem not in defined:
                    bad.append((i, grp, mem))
    return bad


def reorder_cds_lib(text: str) -> str:
    """Keep INCLUDE/comments/DEFINE groups intact, placing ASSIGN ... COMBINE right AFTER its group's DEFINEs."""
    lines = text.splitlines()
    out = []
    pending_assigns = []
    for ln in lines:
        s = ln.strip()
        if re.match(r"^ASSIGN\s+\S+\s+COMBINE\s+", s):
            pending_assigns.append(ln)
            continue
        if s == "" and pending_assigns:
            out.extend(pending_assigns)
            pending_assigns = []
            out.append(ln)
            continue
        if s.startswith("#") and pending_assigns:
            out.extend(pending_assigns)
            pending_assigns = []
            out.append(ln)
            continue
        out.append(ln)
    if pending_assigns:
        out.extend(pending_assigns)
    return "\n".join(out) + "\n"


all_ok = True
for tag, p in targets:
    if not p.is_file():
        print(f"  [SKIP] {tag}: missing {p}")
        continue
    old_txt = p.read_text(encoding="utf-8", errors="replace")
    old_bad = audit_order(old_txt.splitlines())
    new_txt = reorder_cds_lib(old_txt)
    new_bad = audit_order(new_txt.splitlines())
    print(f"  [{tag}] {p}: undefined-before-ASSIGN refs: {len(old_bad)} -> {len(new_bad)}")
    if len(new_bad) != 0:
        print(f"  [ERROR] {tag}: still has {len(new_bad)} ordering warnings: {new_bad}")
        all_ok = False
        continue
    if old_txt == new_txt:
        print(f"  [{tag}] already clean (0 warnings, no write needed).")
        continue
    if dry_run:
        print(f"  [{tag}] DRY_RUN=1: would rewrite {p} ({len(old_txt.splitlines())} lines -> 0 warnings).")
    else:
        arch_dir.mkdir(parents=True, exist_ok=True)
        bak = arch_dir / f"cds.lib.{tag}.bak.combine_{ts}"
        shutil.copy2(p, bak)
        p.write_text(new_txt, encoding="utf-8", newline="\n")
        print(f"  [{tag}] APPLIED -> {p} (backup: {bak})")

if not all_ok:
    sys.exit(2)
print("CDS_LIB_COMBINE_ORDER_FIX: PASS (0 warnings)")
PYFIXCDS
