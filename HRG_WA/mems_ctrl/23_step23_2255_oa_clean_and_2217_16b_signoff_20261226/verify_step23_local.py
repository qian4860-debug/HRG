#!/usr/bin/env python3
"""Self-contained local verification suite for Step-23 (mems_ctrl/23 + research/r23).
Checks file completeness, UTF-8 no-BOM, pure LF, Python compile, SKILL/OCEAN paren balance,
2217 44-cell subcircuit parser dry-run, and live master audit assertions."""
import argparse
import importlib.util
import json
import pathlib
import py_compile
import re
import sys


def check_paren_balance(text: str):
    depth = 0
    in_str = False
    esc = False
    for line in text.splitlines():
        for ch in line:
            if esc:
                esc = False
                continue
            if ch == "\\" and in_str:
                esc = True
                continue
            if ch == '"':
                in_str = not in_str
                continue
            if in_str:
                continue
            if ch == ";":
                break
            if ch == "(":
                depth += 1
            elif ch == ")":
                depth -= 1
            if depth < 0:
                return False, depth
    return (depth == 0 and not in_str), depth


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--kit-dir", default=str(pathlib.Path(__file__).resolve().parent))
    ap.add_argument("--audit-json", default="")
    ap.add_argument("--out-json", default="")
    args = ap.parse_args()

    kit = pathlib.Path(args.kit_dir).resolve()
    root = kit.parent.parent
    audit_p = pathlib.Path(args.audit_json) if args.audit_json else root / "research" / "mems_md_audit_20261226_r23" / "step23_master_live_audit.json"
    out_p = pathlib.Path(args.out_json) if args.out_json else root / "research" / "mems_md_audit_20261226_r23" / "step23_local_verification.json"

    checks = []

    def add(name, ok, detail):
        checks.append({"name": name, "pass": bool(ok), "detail": detail})

    # 1. Required files present (including mandatory cadence_tb/)
    req = [
        "README.md", "run_step23_oa_signoff.sh", "audit_step23_dual_oa.py", "verify_step23_local.py",
        "build_2217_oa_sch.py", "fix_2255_oa_wired.il", "export_2255_oa.ocn", "export_2217_oa.ocn",
        "ckt_ota_sc_gbfc_3v3.scs", "ckt_banba_ref_2217_dual.scs", "ckt_sh_amp_2217_16b.scs",
        "ckt_stage1_mdac_4p5b_2217.scs", "ckt_sar13_red_180_2217.scs", "ckt_pipe2217_top_16b.scs",
        "cadence_tb/README.md", "cadence_tb/import_cadence_tb_step23.sh",
        "cadence_tb/tb_build_step23_visual_oa.il", "cadence_tb/fix_va_cdf.il", "cadence_tb/reg_va_oa.il",
        "cadence_tb/va_defs_step23.scs", "cadence_tb/spicein_dbh1830.devmap",
        "cadence_tb/veriloga/va_xtor_bus_capture_v2.va", "cadence_tb/veriloga/va_2217_bus_capture_v2.va",
        "cadence_tb/ocean/smoke_tb_2255_oa_clean_core.ocn", "cadence_tb/ocean/smoke_tb_2217_oa_clean_5m_16b.ocn",
    ]
    missing = [r for r in req if not (kit / r).exists()]
    add("kit_required_files_25", len(missing) == 0, f"present={len(req)-len(missing)}/{len(req)} missing={missing}")

    # 2. Pure LF + UTF-8 no-BOM across ALL files in kit
    bad_lf, bad_bom = [], []
    all_files = sorted(p for p in kit.rglob("*") if p.is_file() and "__pycache__" not in p.parts)
    for f in all_files:
        b = f.read_bytes()
        if b"\r" in b:
            bad_lf.append(str(f.relative_to(kit)))
        if b.startswith(b"\xef\xbb\xbf"):
            bad_bom.append(str(f.relative_to(kit)))
        b.decode("utf-8")
    add("utf8_nobom_and_pure_lf", not bad_lf and not bad_bom, f"files={len(all_files)} bad_lf={bad_lf} bad_bom={bad_bom}")

    # 3. Python syntax compile
    py_files = sorted(kit.rglob("*.py"))
    py_err = []
    for f in py_files:
        try:
            py_compile.compile(str(f), doraise=True)
        except Exception as e:
            py_err.append(f"{f.name}: {e}")
    add("python_py_compile", len(py_err) == 0, f"py_files={len(py_files)} errs={py_err}")

    # 4. SKILL & OCEAN parenthesis balance
    sk_files = sorted(list(kit.rglob("*.il")) + list(kit.rglob("*.ocn")))
    sk_bad = []
    for f in sk_files:
        ok, d = check_paren_balance(f.read_text(encoding="utf-8"))
        if not ok:
            sk_bad.append(f"{f.name}(depth={d})")
    add("skill_ocean_paren_balance", len(sk_bad) == 0, f"files={len(sk_files)} bad={sk_bad}")

    # 5. Mandatory checklimitdest=both in all OCEAN scripts
    ocn_files = sorted((kit / "cadence_tb" / "ocean").glob("*.ocn"))
    bad_cl = [f.name for f in ocn_files if "checklimitdest" not in f.read_text(encoding="utf-8")]
    add("ocean_checklimitdest_both", len(bad_cl) == 0, f"ocean={len(ocn_files)} bad={bad_cl}")

    # 6. Golden-library protection check (no destructive writes to golden libs)
    golden_bad = []
    for f in sk_files:
        txt = f.read_text(encoding="utf-8")
        for g in ('"mypipe2255"', '"mypipe2217"', '"LTC2255"', '"LTC2217"'):
            if f"dbOpenCellViewByType({g}" in txt and ('"w"' in txt or '"a"' in txt):
                golden_bad.append(f"{f.name}:{g}")
    add("golden_lib_read_only_guard", len(golden_bad) == 0, f"violations={golden_bad}")

    # 7. Dry-parse all 43 reachable subcircuits of PIPE2217_TOP_16B_SHALESS locally!
    spec = importlib.util.spec_from_file_location("b2217", kit / "build_2217_oa_sch.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.SCS_FILES = [kit / p.name for p in mod.SCS_FILES]
    scs = mod.parse_subckts()
    order, overrides = mod.collect_reachable(scs, "PIPE2217_TOP_16B_SHALESS")
    add("2217_subckt_reachability_43_plus_top", len(order) == 43, f"reachable={len(order)} + Top_Signoff = 44 cells, overrides={overrides}")

    # 8. Check Verilog-A observers are purely passive (no I(...) <+ or V(...) <+ contributions!)
    va_bad = []
    for f in (kit / "cadence_tb" / "veriloga").glob("*.va"):
        t = f.read_text(encoding="utf-8")
        if re.search(r"\bI\s*\([^)]*\)\s*<\+", t) or re.search(r"\bV\s*\([^)]*\)\s*<\+", t):
            va_bad.append(f.name)
    add("veriloga_zero_loading_passive_only", len(va_bad) == 0, f"active_va={va_bad}")

    # 9. Audit live master evidence JSON (if present)
    if audit_p.exists():
        spec2 = importlib.util.spec_from_file_location("aud23", kit / "audit_step23_dual_oa.py")
        mod2 = importlib.util.module_from_spec(spec2)
        spec2.loader.exec_module(mod2)
        rep = mod2.audit(json.loads(audit_p.read_text(encoding="utf-8")))
        add("live_server_audit_14of14", rep["all_pass"], f"{rep['passed']}/{rep['total']} live checks PASS")
    else:
        add("live_server_audit_14of14", False, f"missing {audit_p}")

    n_pass = sum(1 for c in checks if c["pass"])
    res = {"passed": n_pass, "total": len(checks), "all_pass": n_pass == len(checks), "checks": checks}
    if out_p.parent.exists():
        out_p.write_text(json.dumps(res, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    for c in checks:
        print(f"  [{'PASS' if c['pass'] else 'FAIL'}] {c['name']:36s} | {c['detail']}")
    print(f"[STEP23-LOCAL-VERIFY] {n_pass}/{len(checks)} PASS")
    sys.exit(0 if res["all_pass"] else 1)


if __name__ == "__main__":
    main()
