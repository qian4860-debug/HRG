#!/usr/bin/env python3
"""Offline self-verification for Step-24 Unconditional 2217 Pure-OA Signoff Kit.
Checks: UTF-8 no-BOM, pure LF, SKILL balanced parens, 6 circuit files -> 46 OA cells parse,
golden-library guard, live CSV recomputation against master audit JSON, and strict auditor.
"""
import argparse, csv, json, math, pathlib, py_compile, sys, tempfile

KIT = pathlib.Path(__file__).resolve().parent

def check_skill_parens(p: pathlib.Path):
    txt = p.read_text(encoding="utf-8")
    depth, in_str, esc = 0, False, False
    for ln, line in enumerate(txt.splitlines(), 1):
        i = 0
        while i < len(line):
            ch = line[i]
            if not in_str and ch == ";":
                break
            if esc:
                esc = False
            elif ch == "\\" and in_str:
                esc = True
            elif ch == '"':
                in_str = not in_str
            elif not in_str:
                if ch == "(": depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth < 0: return False, f"{p.name}:{ln} negative paren depth"
            i += 1
    return (depth == 0 and not in_str), f"depth={depth} in_str={in_str}"

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--r24-dir", default=str(KIT.parent.parent / "research" / "mems_md_audit_20261226_r24"))
    args = ap.parse_args()
    r24 = pathlib.Path(args.r24_dir)

    checks = []
    def chk(name, ok, detail):
        checks.append((name, bool(ok), detail))
        print(f"  [{'PASS' if ok else 'FAIL'}] {name:34s} | {detail}")

    # 1. File inventory & UTF-8 no-BOM + pure LF check
    all_files = sorted(p for p in KIT.rglob("*") if p.is_file() and "__pycache__" not in p.parts)
    bom_bad, crlf_bad = [], []
    for p in all_files:
        raw = p.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"): bom_bad.append(p.name)
        if b"\r\n" in raw: crlf_bad.append(p.name)
        raw.decode("utf-8")
    chk("utf8_nobom_and_lf", len(bom_bad) == 0 and len(crlf_bad) == 0,
        f"{len(all_files)} files checked, bom={len(bom_bad)}, crlf={len(crlf_bad)}")

    # 2. Python syntax compile
    py_files = [p for p in all_files if p.suffix == ".py"]
    for p in py_files:
        py_compile.compile(str(p), doraise=True)
    chk("python_compile_all", True, f"{len(py_files)} Python scripts compiled cleanly")

    # 3. SKILL & OCEAN balanced parens
    sk_files = [p for p in all_files if p.suffix in (".il", ".ocn")]
    sk_errs = []
    for p in sk_files:
        ok, d = check_skill_parens(p)
        if not ok: sk_errs.append(f"{p.name}: {d}")
    chk("skill_ocean_balanced_parens", len(sk_errs) == 0,
        f"{len(sk_files)} SKILL/OCEAN scripts balanced" if not sk_errs else "; ".join(sk_errs))

    # 4. Dry-run build_2217_oa_sch.py -> exact 46 cells + balanced generated SKILL!
    sys.path.insert(0, str(KIT))
    import build_2217_oa_sch as bld
    with tempfile.TemporaryDirectory() as td:
        out_il = pathlib.Path(td) / "test_build_2217.il"
        ncells = bld.generate_skill(KIT, out_il)
        ok_gen, d_gen = check_skill_parens(out_il)
        chk("oa_builder_46cells_and_parens", ncells == 46 and ok_gen,
            f"cells={ncells}, generated SKILL {out_il.stat().st_size}B ({d_gen})")

    # 5. Golden-library write guard check
    guard_ok = all(g in bld.GOLDEN_FORBIDDEN for g in ("mypipe2255", "mypipe2217", "LTC2217a"))
    chk("golden_lib_guard", guard_ok, "All golden libraries blocked from write")

    # 6. Mandatory cadence_tb sub-package completeness
    req_ctb = [
        "cadence_tb/README.md",
        "cadence_tb/tb_build_step24_visual_oa.il",
        "cadence_tb/import_cadence_tb_step24.sh",
        "cadence_tb/reg_va_oa.il",
        "cadence_tb/fix_va_cdf.il",
        "cadence_tb/spicein_dbh1830.devmap",
        "cadence_tb/va_defs_step24.scs",
        "cadence_tb/veriloga/va_2217_bus_capture_v2.va",
        "cadence_tb/veriloga/va_xtor_bus_capture_v2.va",
        "cadence_tb/ocean/smoke_tb_2217_oa_5m_s24.ocn",
        "cadence_tb/ocean/smoke_tb_2217_oa_70m_s24.ocn",
        "cadence_tb/ocean/smoke_tb_2217_oa_shdn_s24.ocn",
    ]
    missing_ctb = [r for r in req_ctb if not (KIT / r).exists()]
    chk("cadence_tb_mandatory_subpkg", len(missing_ctb) == 0,
        f"{len(req_ctb)-len(missing_ctb)}/{len(req_ctb)} mandatory cadence_tb files present")

    # 7. Independent live CSV verification + Strict Auditor on step24_master_live_audit.json
    master_json = r24 / "step24_master_live_audit.json"
    if master_json.exists():
        import audit_step24_2217_oa as aud
        data = json.loads(master_json.read_text(encoding="utf-8"))
        rep = aud.audit(data)
        chk("strict_auditor_master_json", rep["all_pass"], f"{rep['passed']}/{rep['total']} PASS")

        # Recompute 70M 0-clip and SS 25/25 DONE directly from archived live CSVs!
        c70 = list(csv.DictReader((r24 / "live_csv/oa24_2217_03_70m_64pt.csv").open(encoding="utf-8")))[-64:]
        c70_clips = sum(1 for r in c70 if abs(float(r["sar_w"])) >= 9000)
        c70_done = sum(1 for r in c70 if float(r["done"]) > 0.5)
        css = list(csv.DictReader((r24 / "live_csv/oa24_2217_09_pvt_ss.csv").open(encoding="utf-8")))
        css_done = sum(1 for r in css if float(r["done"]) > 0.5)
        css_zeros = sum(1 for r in css if int(float(r["sar_w"])) == -8319)
        chk("live_csv_independent_replay",
            c70_done == 64 and c70_clips == 0 and css_done == 25 and css_zeros == 0,
            f"70M DONE={c70_done}/64 clips={c70_clips}; SS DONE={css_done}/25 zeros={css_zeros}")
    else:
        chk("strict_auditor_master_json", False, f"Missing {master_json}")

    n_ok = sum(1 for _, ok, _ in checks if ok)
    print(f"[STEP24-LOCAL-VERIFY] {n_ok}/{len(checks)} PASS")
    sys.exit(0 if n_ok == len(checks) else 1)

if __name__ == "__main__":
    main()
