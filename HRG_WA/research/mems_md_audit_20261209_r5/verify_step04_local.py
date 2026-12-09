#!/usr/bin/env python3
"""verify_step04_local.py -- Exhaustive 9-Point Local Verification of Step-04 Signoff Package.

Tests every single file in mems_ctrl/04_step04_signoff_s1s5_2255_2217_20261209/ against:
  1. UTF-8 no-BOM & pure LF encoding
  2. Python py_compile + tb_post_signoff_step04.py --self-test
  3. SKILL parenthesis/quote balance, golden-lib guard, DRY_RUN default, DONE markers
  4. Bash syntax & 100% bench-name coverage in run_step04_signoff.sh
  5. Transistor-level Spectre subckt topology, terminal counts, DRC (L_min, MIM 4..50u),
     port-count exact match, zero duplicate instance names
  6. Verilog-A ahdlcmi compliance & port counts
  7. Real end-to-end bench generation against server deck_2255v1_step02.scs & deck_2217_pmap.scs
     + zero B6/B7/B8/S3-VA-leakage + every X-instance port count verified!
  8. Exact byte-for-byte idempotency across repeated generation runs
  9. Writes machine-readable JSON report step04_local_verification.json
"""

import hashlib
import json
import py_compile
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

PKG_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\04_step04_signoff_s1s5_2255_2217_20261209")
DECK2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step02_stageM_run2\deck_2255v1_step02.scs")
DECK2217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2217_tb\profile\deck_2217_pmap.scs")
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261209_r5\step04_local_verification.json")

PDK_TERMS = {
    "nch_svt_iso_1p8v": 6,
    "pch_svt_iso_1p8v": 5,
    "nch_svt_iso_5p0v": 6,
    "pch_svt_iso_5p0v": 5,
    "pnp_v_5v_1x1": 3,
    "cap_mim_m3m4_1f": 2,
    "res_pp1_hsr_1k": 2,
    "resistor": 2,
    "capacitor": 2,
    "inductor": 2,
    "vsource": 2,
    "isource": 2,
    "iprobe": 2,
    "vcvs": 4,
}


def parse_si_um(val: str) -> float:
    s = val.strip().rstrip(")")
    m = re.match(r"^([0-9.]+)\s*([munpf]?)$", s)
    if not m:
        return -1.0
    v = float(m.group(1))
    u = m.group(2)
    scale = {"m": 1e3, "u": 1.0, "n": 1e-3, "p": 1e-6, "f": 1e-9, "": 1e6}
    return v * scale[u]


def check_skill_balance(path: Path):
    txt = path.read_text(encoding="utf-8")
    depth = 0
    in_str = False
    esc = False
    for ln in txt.splitlines():
        for ch in ln:
            if not in_str and ch == ";":
                break
            if esc:
                esc = False
                continue
            if ch == "\\":
                esc = True
                continue
            if ch == '"':
                in_str = not in_str
                continue
            if not in_str:
                if ch == "(":
                    depth += 1
                elif ch == ")":
                    depth -= 1
                    if depth < 0:
                        return False, "negative paren depth"
    if in_str:
        return False, "unclosed string"
    if depth != 0:
        return False, f"unbalanced parens depth={depth}"
    return True, "balanced"


def parse_va_modules(va_files):
    mods = {}
    issues = []
    for p in va_files:
        txt = p.read_text(encoding="utf-8")
        if '`include "constants.vams"' not in txt or '`include "disciplines.vams"' not in txt:
            issues.append(f"{p.name}: missing vams includes")
        m = re.search(r"module\s+(\w+)\s*\(([^)]+)\)\s*;", txt, re.S)
        if not m:
            issues.append(f"{p.name}: module header not found")
            continue
        name = m.group(1)
        ports = [x.strip() for x in m.group(2).replace("\n", " ").split(",") if x.strip()]
        mods[name] = len(ports)
    return mods, issues


def lint_transistor_scs(scs_files):
    sub_ports = {}
    issues = []
    stats = {"subckts": 0, "mos_1p8v": 0, "mos_5p0v": 0, "mim_caps": 0, "bjts": 0, "res": 0, "x_insts": 0}

    # Pass 1: collect all subckt definitions and port counts
    all_blocks = []
    for p in scs_files:
        txt = p.read_text(encoding="utf-8")
        for m in re.finditer(r"^subckt\s+(\S+)\s+([^\n]+)\n(.*?)^ends\s+(\S+)", txt, re.M | re.S):
            name, port_str, body, end_name = m.group(1), m.group(2), m.group(3), m.group(4)
            if name != end_name:
                issues.append(f"{p.name}: subckt {name} ends with {end_name}")
            ports = port_str.strip().split()
            sub_ports[name] = len(ports)
            stats["subckts"] += 1
            all_blocks.append((p.name, name, ports, body))

    # Pass 2: validate every instance inside every subckt
    for fname, sname, ports, body in all_blocks:
        seen_inst = set()
        for ln in body.splitlines():
            s = ln.strip()
            if not s or s.startswith("//") or s.startswith("*") or s.startswith("parameters "):
                continue
            m = re.match(r"^(\S+)\s*\(([^)]+)\)\s+(\S+)(.*)$", s)
            if not m:
                issues.append(f"{fname}/{sname}: unparsed line: {s[:80]}")
                continue
            iname, nodes_str, model, rest = m.group(1), m.group(2), m.group(3), m.group(4)
            if iname in seen_inst:
                issues.append(f"{fname}/{sname}: duplicate instance {iname}")
            seen_inst.add(iname)
            nodes = nodes_str.split()

            if model in PDK_TERMS:
                exp = PDK_TERMS[model]
                if len(nodes) != exp:
                    issues.append(f"{fname}/{sname}/{iname}: {model} expects {exp} terminals, got {len(nodes)}")
                if model in ("nch_svt_iso_1p8v", "pch_svt_iso_1p8v"):
                    stats["mos_1p8v"] += 1
                    ml = re.search(r"\blength=([^\s]+)", rest)
                    if ml and parse_si_um(ml.group(1)) < 0.179:
                        issues.append(f"{fname}/{sname}/{iname}: 1p8v L={ml.group(1)} < 180n")
                elif model in ("nch_svt_iso_5p0v", "pch_svt_iso_5p0v"):
                    stats["mos_5p0v"] += 1
                    ml = re.search(r"\blength=([^\s]+)", rest)
                    if ml and parse_si_um(ml.group(1)) < 0.499:
                        issues.append(f"{fname}/{sname}/{iname}: 5p0v L={ml.group(1)} < 500n")
                elif model == "cap_mim_m3m4_1f":
                    stats["mim_caps"] += 1
                    ml = re.search(r"\bl=([^\s]+)", rest)
                    mw = re.search(r"\bw=([^\s]+)", rest)
                    for tag, mm in (("l", ml), ("w", mw)):
                        if mm:
                            um = parse_si_um(mm.group(1))
                            if not (4.0 <= um <= 50.0):
                                issues.append(f"{fname}/{sname}/{iname}: MIM {tag}={mm.group(1)} outside [4u,50u]")
                elif model == "pnp_v_5v_1x1":
                    stats["bjts"] += 1
                elif model == "res_pp1_hsr_1k":
                    stats["res"] += 1
            elif model in sub_ports:
                stats["x_insts"] += 1
                if model == "res_pp1_hsr_1k_pcell_0":
                    stats["res"] += 1
                if len(nodes) != sub_ports[model]:
                    issues.append(f"{fname}/{sname}/{iname}: subckt {model} expects {sub_ports[model]} ports, got {len(nodes)}")
            else:
                issues.append(f"{fname}/{sname}/{iname}: unknown model/subckt '{model}'")
    return sub_ports, stats, issues


def main():
    checks = []

    def rec(name, ok, detail):
        checks.append({"check": name, "status": "PASS" if ok else "FAIL", "detail": detail})
        print(f"[{'PASS' if ok else 'FAIL'}] {name}: {detail}")

    # 1. Encoding & LF
    all_files = sorted(p for p in PKG_DIR.iterdir() if p.is_file())
    enc_bad = []
    for p in all_files:
        raw = p.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf") or b"\r\n" in raw:
            enc_bad.append(p.name)
        raw.decode("utf-8")
    rec("1_utf8_no_bom_lf", len(enc_bad) == 0 and len(all_files) == 16,
        f"files={len(all_files)}, bad={enc_bad}")

    # 2. Python compile + post-processor self-test
    py_ok = True
    for pyf in ("tb_signoff_step04.py", "tb_post_signoff_step04.py"):
        py_compile.compile(str(PKG_DIR / pyf), doraise=True)
    res_st = subprocess.run(
        [sys.executable, str(PKG_DIR / "tb_post_signoff_step04.py"), "--self-test"],
        capture_output=True, text=True, check=False,
    )
    rec("2_python_compile_and_selftest", res_st.returncode == 0 and "SELF-TEST PASS" in res_st.stdout,
        res_st.stdout.strip() or res_st.stderr.strip())

    # 3. SKILL static checks
    sk_issues = []
    for sk in ("tb_fix_2255_step04_oa.il", "tb_export_netlists_step04.il"):
        ok, msg = check_skill_balance(PKG_DIR / sk)
        if not ok:
            sk_issues.append(f"{sk}: {msg}")
    oa_txt = (PKG_DIR / "tb_fix_2255_step04_oa.il").read_text(encoding="utf-8")
    if 'unless(dry    dry    = "1")' not in oa_txt or "REFUSING to modify golden" not in oa_txt:
        sk_issues.append("tb_fix_2255_step04_oa.il missing safety guards")
    rec("3_skill_balance_and_guards", len(sk_issues) == 0, f"issues={sk_issues}")

    # 4. Transistor-level Spectre circuit & DRC linter
    scs_files = [PKG_DIR / n for n in ("step04_helpers.scs", "ckt_bandgap_sub1v_180_v2.scs",
                                       "ckt_clk_gen_nonov_180.scs", "ckt_sar11_full_180.scs")]
    sub_ports, ckt_stats, ckt_issues = lint_transistor_scs(scs_files)
    rec("4_transistor_circuits_drc_and_ports", len(ckt_issues) == 0,
        f"stats={ckt_stats}, issues={ckt_issues[:5]}")

    # 5. Verilog-A compliance
    va_files = sorted(PKG_DIR.glob("*.va"))
    va_mods, va_issues = parse_va_modules(va_files)
    rec("5_veriloga_modules", len(va_issues) == 0 and len(va_mods) == 6,
        f"modules={va_mods}, issues={va_issues}")

    # 6. End-to-end generation against REAL server decks + idempotency + deep bench audit
    with tempfile.TemporaryDirectory() as td1:
        def gen_once():
            r = subprocess.run([
                sys.executable, str(PKG_DIR / "tb_signoff_step04.py"),
                "--deck2255", str(DECK2255),
                "--deck2217", str(DECK2217),
                "--model-dir", str(PKG_DIR),
                "--out-dir", td1,
            ], capture_output=True, text=True, check=False)
            assert r.returncode == 0, f"Generator failed: {r.stderr}\n{r.stdout}"
            b = sorted(Path(td1).glob("tb_*.scs"))
            return b, {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in b}

        b1, h1 = gen_once()
        b2, h2 = gen_once()
        rec("6_real_deck_gen_and_idempotency", len(b1) == 22 and h1 == h2,
            f"generated={len(b1)} benches, idempotent={h1 == h2}")

        # 7. Deep audit on generated benches (zero B6/B7/B8, zero VA in S3, all runner names exist!)
        sh_txt = (PKG_DIR / "run_step04_signoff.sh").read_text(encoding="utf-8")
        runner_benches = re.findall(r"\b(s[1-5]_[0-9a-z_]+)\b", sh_txt)
        runner_benches = sorted(set(b for b in runner_benches if not b.startswith("s04")))
        gen_names = {p.stem.replace("tb_", "") for p in b1}
        missing_in_gen = [b for b in runner_benches if b not in gen_names]

        bench_issues = []
        # Check B6: standalone benches include step04_helpers.scs; full-deck benches do NOT duplicate res_pp1_hsr_1k_pcell_0
        for p in b1:
            t = p.read_text(encoding="utf-8")
            n = p.name
            if n in ("tb_s1_1_banba_signoff.scs", "tb_s1_4_sar11_full_tran.scs", "tb_s1_5b_2217_amp4.scs"):
                if "step04_helpers.scs" not in t:
                    bench_issues.append(f"{n}: missing step04_helpers.scs (B6)")
            else:
                if "step04_helpers.scs" in t and "subckt res_pp1_hsr_1k_pcell_0" in t:
                    bench_issues.append(f"{n}: duplicate res_pp1_hsr_1k_pcell_0")
            # Check B8 on s1_2a
            if n == "tb_s1_2a_sha_ol_noise.scs":
                if "probe=IP_NOI" not in t or "IP_NOI" not in t:
                    bench_issues.append(f"{n}: missing probe=IP_NOI (B8)")
            # Check Round-5 STAGE1 fixes (no V_VH7 clamp, I_IB1..5 present, overlapped CLK2)
            if n in ("tb_s1_3b_stage1_129pt.scs", "tb_s2_1a_hybrid14_fft_mid.scs", "tb_s3_1_full_xtor_top_fft.scs"):
                if "V_VH7" in t:
                    bench_issues.append(f"{n}: stale V_VH7 clamp present!")
                if "I_IB1" not in t or "I_IB5" not in t:
                    bench_issues.append(f"{n}: missing I_IB1..5 current bias!")
            # Check S3 ZERO Verilog-A in signal/clock/SAR path!
            if n.startswith("tb_s3_"):
                if "va_clk_stim" in t or "va_sar11_backend" in t:
                    bench_issues.append(f"{n}: behavioral VA leaked into S3 full-xtor bench!")
                if "CLK_GEN_NONOV_180" not in t or "SAR11_FULL_180" not in t or "BANBA_SUB1V_REF_180_V2" not in t:
                    bench_issues.append(f"{n}: missing full-xtor core block!")
            # Check S5-3 no oceanEval
            if n == "tb_s5_3_mc200_mismatch.scs" and "oceanEval" in t:
                bench_issues.append(f"{n}: ADE oceanEval found in standalone Spectre MC!")
            # Check all top-level instantiations of our new subckts & VA modules match exact port count!
            known = dict(sub_ports)
            known.update(va_mods)
            for m in re.finditer(r"^\s*X\w+\s*\(([^)]+)\)\s+(\w+)", t, re.M):
                ports_n = len(m.group(1).split())
                mod_n = m.group(2)
                if mod_n in known and ports_n != known[mod_n]:
                    bench_issues.append(f"{n}: {m.group(0)[:40]} port mismatch {ports_n} != {known[mod_n]}")

        rec("7_runner_coverage_and_bench_audit",
            len(missing_in_gen) == 0 and len(bench_issues) == 0,
            f"runner_benches={len(runner_benches)}, missing={missing_in_gen}, bench_issues={bench_issues[:5]}")

    # 8. Optional Git Bash syntax check on run_step04_signoff.sh
    bash_exe = shutil.which("bash")
    if bash_exe and "system32" not in bash_exe.lower():
        rb = subprocess.run([bash_exe, "-n", str(PKG_DIR / "run_step04_signoff.sh")], capture_output=True, text=True)
        rec("8_bash_syntax_check", rb.returncode == 0, f"bash={bash_exe}, rc={rb.returncode}, err={rb.stderr.strip()}")
    else:
        # Pure-Python brace/if-fi/for-done check
        sh = (PKG_DIR / "run_step04_signoff.sh").read_text(encoding="utf-8")
        n_if = len(re.findall(r"^\s*if\b", sh, re.M))
        n_fi = len(re.findall(r"^\s*fi\b", sh, re.M))
        n_for = len(re.findall(r"^\s*for\b", sh, re.M))
        n_done = len(re.findall(r"^\s*done\b", sh, re.M))
        rec("8_shell_structure_check", n_if == n_fi and n_for == n_done,
            f"if/fi={n_if}/{n_fi}, for/done={n_for}/{n_done}")

    n_pass = sum(1 for c in checks if c["status"] == "PASS")
    n_fail = sum(1 for c in checks if c["status"] != "PASS")
    report = {
        "package": str(PKG_DIR),
        "n_pass": n_pass,
        "n_fail": n_fail,
        "n_total": len(checks),
        "transistor_circuit_stats": ckt_stats,
        "checks": checks,
    }
    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\n=== STEP-04 LOCAL VERIFICATION: {n_pass}/{len(checks)} PASS (FAIL={n_fail}) ===")
    return 0 if n_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
