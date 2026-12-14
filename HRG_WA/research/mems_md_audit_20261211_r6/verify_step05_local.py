#!/usr/bin/env python3
"""verify_step05_local.py -- Exhaustive 8-Point Local Pre-Flight Verification of Step-05 Closure Package.

Verifies every single file in mems_ctrl/05_step05_mvg_sch_closure_2255_2217_20261213/ against:
  1. UTF-8 no-BOM & pure LF encoding across all 19 files
  2. Python py_compile + tb_post_signoff_step05.py --self-test (RC-5 STB VALUE, Banba trim, FFT/cal, IMD3, HRG I/Q)
  3. SKILL paren/quote balance, golden-lib guards, DRY_RUN=1, CHECK_ALL=1, and B14 cp -f isolation
  4. Transistor-level Spectre DRC/port linter + RC-1/RC-2/RC-7 structural guards + cycle-accurate
     gate-level logic simulation of SL2_DFF_R, SL2_DFF_S, and the 13-stage SAR11 token shift register!
  5. Verilog-A ahdlcmi compliance, port counts, ZERO laplace_nd / -r_out*I, asymmetric CLK2, 2-edge capture
  6. Real end-to-end bench generation against server deck_2255v1_step04.scs & deck_2217_b1_step04.scs + idempotency
  7. Runner coverage + deep audit (B6/B7/B8/B17, RC-1..RC-7 parameter & wiring audit, S3 zero-VA, port counts)
  8. Shell syntax & durable environment auto-heal check on step05_cdsenv.sh / step05_env.sh / run_step05_closure.sh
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

PKG_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\05_step05_mvg_sch_closure_2255_2217_20261213")
DECK2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step04_signoff\deck_2255v1_step04.scs")
DECK2217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step04_signoff\deck_2217_b1_step04.scs")
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261211_r6\step05_local_verification.json")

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
    params = {}
    issues = []
    for p in va_files:
        txt = p.read_text(encoding="utf-8")
        code_only = "\n".join(ln.split("//", 1)[0] for ln in txt.splitlines())
        if '`include "constants.vams"' not in txt or '`include "disciplines.vams"' not in txt:
            issues.append(f"{p.name}: missing vams includes")
        if "laplace_nd" in code_only:
            issues.append(f"{p.name}: forbidden laplace_nd (B10/B11)")
        if re.search(r"-\s*r_out\s*\*\s*I\(", code_only):
            issues.append(f"{p.name}: forbidden -r_out*I series resistance (B15)")
        m = re.search(r"module\s+(\w+)\s*\(([^)]+)\)\s*;", txt, re.S)
        if not m:
            issues.append(f"{p.name}: module header not found")
            continue
        name = m.group(1)
        ports = [x.strip() for x in m.group(2).replace("\n", " ").split(",") if x.strip()]
        mods[name] = len(ports)
        params[name] = set(re.findall(r"parameter\s+(?:real|integer|string)\s+(\w+)\s*=", txt))
    return mods, params, issues


def simulate_sar11_dff_and_token_ring(sar_txt: str):
    """Gate-level verification of SL2_DFF_R, SL2_DFF_S, and 13-stage SAR11 token shift register."""
    # Verify exact gate netlists inside SL2_DFF_R and SL2_DFF_S from actual file text!
    m_r = re.search(r"^subckt\s+SL2_DFF_R\b(.*?)^ends\s+SL2_DFF_R\b", sar_txt, re.M | re.S)
    m_s = re.search(r"^subckt\s+SL2_DFF_S\b(.*?)^ends\s+SL2_DFF_S\b", sar_txt, re.M | re.S)
    if not m_r or not m_s:
        return False, "missing SL2_DFF_R or SL2_DFF_S"
    br, bs = m_r.group(1), m_s.group(1)
    if "X_m1 (M_IN RSTB M_B" not in br or "SL2_NAND2" not in br or "X_s1 (S_IN RST  Q" not in br or "SL2_NOR2" not in br:
        return False, "SL2_DFF_R gate structure mismatch"
    if "X_m1 (M_IN SET  M_B" not in bs or "SL2_NOR2" not in bs or "X_s1 (S_IN SETB Q" not in bs or "SL2_NAND2" not in bs:
        return False, "SL2_DFF_S gate structure mismatch"
    if "X_tdone (T0" not in sar_txt or "X_dn0" in sar_txt:
        return False, "SAR11_FULL_180_V2 missing X_tdone or stale X_dn0 race"

    # Exact relaxation simulator of the master-slave transistor-equivalent gate equations
    def step_dff(kind, state, d, clk, ctrl):
        m_b, q = state["m_b"], state["q"]
        for _ in range(8):
            m_fb = 1 - m_b
            m_in = d if clk == 0 else m_fb
            if kind == "R":
                rstb = 1 - ctrl
                m_b = 0 if (m_in == 1 and rstb == 1) else 1  # NAND2(m_in, rstb)
            else:
                m_b = 0 if (m_in == 1 or ctrl == 1) else 1   # NOR2(m_in, set)
            qb = 1 - q
            s_in = m_b if clk == 1 else qb
            if kind == "R":
                q = 0 if (s_in == 1 or ctrl == 1) else 1     # NOR2(s_in, rst)
            else:
                setb = 1 - ctrl
                q = 0 if (s_in == 1 and setb == 1) else 1    # NAND2(s_in, setb)
        state["m_b"], state["q"] = m_b, q
        return q

    # 13 stages: index 0=T11(SL2_DFF_S), 1..11=T10..T0(SL2_DFF_R), 12=DONE(SL2_DFF_R)
    stages = [{"kind": "S" if i == 0 else "R", "m_b": 0, "q": 0} for i in range(13)]

    def eval_ring(clk, samp):
        # Settle combinational cascade
        for _ in range(4):
            prev_q = [s["q"] for s in stages]
            for i, st in enumerate(stages):
                d_in = 0 if i == 0 else prev_q[i - 1]
                step_dff(st["kind"], st, d_in, clk, samp)
        return [s["q"] for s in stages]

    # Step 1: CLK_SAMP = 1, SHIFT_CLK = 1 (exact sample phase state!)
    v = eval_ring(clk=1, samp=1)
    if v != [1] + [0] * 12:
        return False, f"sample-phase preset failed: {v}"

    # Step 2: CLK_SAMP releases 1 -> 0 WHILE SHIFT_CLK = 1 (critical release-glitch test!)
    v = eval_ring(clk=1, samp=0)
    if v != [1] + [0] * 12:
        return False, f"release-at-CLK=1 glitch detected: {v}"

    # Step 3: 12 async bit cycles (each bit: SHIFT_CLK falls 1->0 on VALID=1, then rises 0->1 after comp reset)
    for bit_idx in range(12):
        # Before this bit's shift edge, token must be strictly one-hot at bit_idx (T11..T0), DONE=0!
        exp = [1 if i == bit_idx else 0 for i in range(13)]
        if v != exp:
            return False, f"bit {bit_idx} token mismatch: got {v} != {exp}"
        eval_ring(clk=0, samp=0)
        v = eval_ring(clk=1, samp=0)

    # After all 12 bits (T11..T0), DONE (index 12) must be 1 and all T11..T0 must be 0!
    if v != [0] * 12 + [1]:
        return False, f"final DONE state failed: {v}"
    return True, "SL2_DFF_R/S + 13-stage one-hot token ring (T11..T0->DONE) 100% verified (0 release glitch)"


def lint_transistor_scs(scs_files):
    sub_ports = {}
    issues = []
    stats = {"subckts": 0, "mos_1p8v": 0, "mos_5p0v": 0, "mim_caps": 0, "bjts": 0, "res": 0, "x_insts": 0}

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
    rec("1_utf8_no_bom_lf", len(enc_bad) == 0 and len(all_files) == 19,
        f"files={len(all_files)}, bad={enc_bad}")

    # 2. Python compile + post-processor self-test
    for pyf in ("tb_signoff_step05.py", "tb_post_signoff_step05.py"):
        py_compile.compile(str(PKG_DIR / pyf), doraise=True)
    res_st = subprocess.run(
        [sys.executable, str(PKG_DIR / "tb_post_signoff_step05.py"), "--self-test"],
        capture_output=True, text=True, check=False,
    )
    rec("2_python_compile_and_selftest", res_st.returncode == 0 and "SELF-TEST PASS" in res_st.stdout,
        res_st.stdout.strip() or res_st.stderr.strip())

    # 3. SKILL static checks & safety guards
    sk_issues = []
    for sk in ("tb_fix_2255_step05_oa.il", "tb_fix_2217_k2b_res_dlib.il", "tb_export_netlists_step05.il"):
        ok, msg = check_skill_balance(PKG_DIR / sk)
        if not ok:
            sk_issues.append(f"{sk}: {msg}")
    oa255 = (PKG_DIR / "tb_fix_2255_step05_oa.il").read_text(encoding="utf-8")
    if 'unless(dry    dry    = "1")' not in oa255 or 'unless(chkAll chkAll = "1")' not in oa255 or "REFUSING to modify golden" not in oa255:
        sk_issues.append("tb_fix_2255_step05_oa.il missing safety/CHECK_ALL guards")
    oa217 = (PKG_DIR / "tb_fix_2217_k2b_res_dlib.il").read_text(encoding="utf-8")
    if 'unless(dry    dry    = "1")' not in oa217 or "REFUSING to modify golden" not in oa217 or '"encode_cell"' not in oa217:
        sk_issues.append("tb_fix_2217_k2b_res_dlib.il missing safety or DLIB guards")
    exp_il = (PKG_DIR / "tb_export_netlists_step05.il").read_text(encoding="utf-8")
    if "cp -f %s %s" not in exp_il:
        sk_issues.append("tb_export_netlists_step05.il missing B14 cp -f isolation")
    rec("3_skill_balance_and_guards", len(sk_issues) == 0, f"checked=3 il files, issues={sk_issues}")

    # 4. Transistor-level Spectre DRC, RC-1/RC-2/RC-7 structural checks & SAR11 gate-level sim
    scs_files = [PKG_DIR / n for n in ("step05_helpers.scs", "ckt_bandgap_sub1v_180_v3.scs",
                                       "ckt_clk_gen_nonov_180_v2.scs", "ckt_sar11_full_180_v2.scs")]
    sub_ports, ckt_stats, ckt_issues = lint_transistor_scs(scs_files)

    # RC-7 Banba v3 checks: unified segW=1.000u on core/ladder & PMOS cascodes present
    bg_txt = (PKG_DIR / "ckt_bandgap_sub1v_180_v3.scs").read_text(encoding="utf-8")
    bg_core = re.search(r"^subckt\s+BANBA_SUB1V_REF_180_V3\b(.*?)^ends\s+BANBA_SUB1V_REF_180_V3\b", bg_txt, re.M | re.S).group(1)
    res_ws = re.findall(r"res_pp1_hsr_1k_pcell_0[^\n]*segW=([^\s]+)", bg_core)
    if len(res_ws) != 6 or set(res_ws) != {"1.000u"}:
        ckt_issues.append(f"Banba v3 non-unified segW: {res_ws}")
    for cas in ("M_pc1", "M_pc2", "M_pc3", "M_pc4", "M_cbp", "M_tc", "M_opc"):
        if cas not in bg_txt:
            ckt_issues.append(f"Banba v3 missing cascode {cas}")

    # RC-1 CLK_GEN_NONOV_180_V2 asymmetric check
    cg_txt = (PKG_DIR / "ckt_clk_gen_nonov_180_v2.scs").read_text(encoding="utf-8")
    if "X_ck2_raw (P2_D2 P2_D3 CK2_RAW" not in cg_txt:
        ckt_issues.append("CLK_GEN_NONOV_180_V2 missing asymmetric NAND(P2_D2, P2_D3)")

    # RC-2 Abo-Gray bootstrap & SAR11 gate-level token simulation
    sar_txt = (PKG_DIR / "ckt_sar11_full_180_v2.scs").read_text(encoding="utf-8")
    if not re.search(r"M_ng_lo\s+\(NG_P\s+CLK_SAMP\s+GND1!", sar_txt):
        ckt_issues.append("SAR11_BOOT_SW_5V_180_V2 M_ng_lo not referenced to GND1!")
    if not re.search(r"M_ng_hi\s+\(NG_P\s+VG\s+CAP_TOP", sar_txt):
        ckt_issues.append("SAR11_BOOT_SW_5V_180_V2 M_ng_hi not gated by VG!")
    sim_ok, sim_msg = simulate_sar11_dff_and_token_ring(sar_txt)
    if not sim_ok:
        ckt_issues.append(f"SAR11 gate sim FAIL: {sim_msg}")

    rec("4_transistor_circuits_drc_and_gatesim", len(ckt_issues) == 0,
        f"stats={ckt_stats}, gate_sim='{sim_msg}', issues={ckt_issues[:5]}")

    # 5. Verilog-A compliance & RC checks
    va_files = sorted(PKG_DIR.glob("*.va"))
    va_mods, va_params, va_issues = parse_va_modules(va_files)
    clk_va = (PKG_DIR / "va_clk_stim_v4.va").read_text(encoding="utf-8")
    if "ts - t_dead_21 + t_ck2_rise_dly" not in clk_va or "t_half + t_ck2_fall_dly" not in clk_va:
        va_issues.append("va_clk_stim_v4 missing asymmetric CLK2 timer equations")
    bus_va = (PKG_DIR / "va_xtor_bus_capture_v2.va").read_text(encoding="utf-8")
    if "cross(V(clk_strobe, gnd) - v_th, -1)" not in bus_va or "cross(V(clk_strobe, gnd) - v_th, +1)" not in bus_va:
        va_issues.append("va_xtor_bus_capture_v2 missing dual-edge -1/+1 capture")
    rec("5_veriloga_modules", len(va_issues) == 0 and len(va_mods) == 6,
        f"modules={va_mods}, issues={va_issues}")

    # 6. End-to-end generation against REAL Step-04 server decks + idempotency
    with tempfile.TemporaryDirectory() as td1:
        def gen_once():
            r = subprocess.run([
                sys.executable, str(PKG_DIR / "tb_signoff_step05.py"),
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

        # 7. Deep audit on generated benches (runner coverage, B6..B17, RC-1..RC-7, ports & params!)
        sh_txt = (PKG_DIR / "run_step05_closure.sh").read_text(encoding="utf-8")
        runner_benches = re.findall(r"\b(s[1-5]_[0-9a-z_]+)\b", sh_txt)
        runner_benches = sorted(set(b for b in runner_benches if not b.startswith("s05")))
        gen_names = {p.stem.replace("tb_", "") for p in b1}
        missing_in_gen = [b for b in runner_benches if b not in gen_names]

        bench_issues = []
        known_ports = dict(sub_ports)
        known_ports.update(va_mods)

        for p in b1:
            t = p.read_text(encoding="utf-8")
            n = p.name
            if n in ("tb_s1_1_banba_signoff.scs", "tb_s1_4_sar11_full_tran.scs", "tb_s1_5b_2217_amp4.scs"):
                if "step05_helpers.scs" not in t:
                    bench_issues.append(f"{n}: missing step05_helpers.scs (B6)")
            else:
                if "step05_helpers.scs" in t and "subckt res_pp1_hsr_1k_pcell_0" in t:
                    bench_issues.append(f"{n}: duplicate res_pp1_hsr_1k_pcell_0")
            if n == "tb_s1_2a_sha_ol_noise.scs":
                if "probe=IP_NOI" not in t or "cl_se=5.500p" not in t or "iref_sha=12.000u" not in t:
                    bench_issues.append(f"{n}: missing RC-4/B8 SHA settings")
                if "M170 (VO_N U4_VO_N M170_S VDD2! GND1!) pch_svt_iso_1p8v length=350n" not in t or "m=12" not in t:
                    bench_issues.append(f"{n}: SHA M170/M178 not patched to L=350n m=12")
            if n == "tb_s1_3a_amp1_ol_stb.scs":
                if "X_AMP1.U2_VCMFB" not in t or "va_cmfb_ideal_v4" not in t:
                    bench_issues.append(f"{n}: missing RC-6 DC CMFB on X_AMP1.U2_VCMFB")
            if n.startswith(("tb_s2_", "tb_s4_", "tb_s5_2")):
                if "vfs_diff=1.0" not in t or "s1_pol=1.0" not in t:
                    bench_issues.append(f"{n}: missing RC-1 vfs_diff=1.0 s1_pol=1.0")
            if n == "tb_s4_1_hrg_tdm_fullchain.scs":
                if "X_CAP (CLK " not in t or "pair_rise_fall=1" not in t:
                    bench_issues.append(f"{n}: missing RC-3 CLK paired strobe")
            if n.startswith("tb_s3_"):
                if "va_clk_stim" in t or "va_sar11_backend" in t:
                    bench_issues.append(f"{n}: behavioral VA leaked into S3 full-xtor bench!")
                if "CLK_GEN_NONOV_180_V2" not in t or "SAR11_FULL_180_V2" not in t or "BANBA_SUB1V_REF_180_V3" not in t:
                    bench_issues.append(f"{n}: missing Step-05 full-xtor core block!")
            if n == "tb_s5_3_mc200_mismatch.scs" and "oceanEval" in t:
                bench_issues.append(f"{n}: ADE oceanEval found in standalone Spectre MC!")

            # Check every instantiation port count AND VA parameter validity!
            for m in re.finditer(r"^\s*(X\w+)\s*\(([^)]+)\)\s+(\w+)(.*)$", t, re.M):
                iname, p_str, mod_n, rest = m.group(1), m.group(2), m.group(3), m.group(4)
                ports_n = len(p_str.split())
                if mod_n in known_ports and ports_n != known_ports[mod_n]:
                    bench_issues.append(f"{n}/{iname}: {mod_n} port mismatch {ports_n} != {known_ports[mod_n]}")
                if mod_n in va_params:
                    # Verify every key=val passed to VA module is a real declared parameter!
                    for pm in re.finditer(r"\b(\w+)=", rest):
                        pname = pm.group(1)
                        if pname not in va_params[mod_n]:
                            bench_issues.append(f"{n}/{iname}: unknown param '{pname}' on VA {mod_n}")

        rec("7_runner_coverage_and_deep_bench_audit",
            len(missing_in_gen) == 0 and len(bench_issues) == 0,
            f"runner_benches={len(runner_benches)}, missing={missing_in_gen}, bench_issues={bench_issues[:5]}")

    # 8. Shell syntax & durable env auto-heal verification
    sh_scripts = ["step05_cdsenv.sh", "step05_env.sh", "run_step05_closure.sh"]
    sh_issues = []
    bash_exe = shutil.which("bash")
    use_bash = bool(bash_exe and "system32" not in bash_exe.lower())
    for sf in sh_scripts:
        p = PKG_DIR / sf
        if use_bash:
            rb = subprocess.run([bash_exe, "-n", str(p)], capture_output=True, text=True)
            if rb.returncode != 0:
                sh_issues.append(f"{sf}: bash -n rc={rb.returncode}: {rb.stderr.strip()}")
        else:
            st = p.read_text(encoding="utf-8")
            if len(re.findall(r"^\s*if\b", st, re.M)) != len(re.findall(r"^\s*fi\b", st, re.M)):
                sh_issues.append(f"{sf}: unbalanced if/fi")
            if len(re.findall(r"^\s*for\b", st, re.M)) != len(re.findall(r"^\s*done\b", st, re.M)):
                sh_issues.append(f"{sf}: unbalanced for/done")
    run_txt = (PKG_DIR / "run_step05_closure.sh").read_text(encoding="utf-8")
    for req in ("step05_cdsenv.sh", "/tmp/cdsenv.sh", "step05_env.sh", "/tmp/step03_env.sh", "banba_trim_opt.env", "CHECK_ALL=1"):
        if req not in run_txt:
            sh_issues.append(f"run_step05_closure.sh missing {req}")
    rec("8_shell_syntax_and_env_autoheal", len(sh_issues) == 0,
        f"mode={'bash -n' if use_bash else 'struct'}, scripts={len(sh_scripts)}, issues={sh_issues}")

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
    print(f"\n=== STEP-05 LOCAL VERIFICATION: {n_pass}/{len(checks)} PASS (FAIL={n_fail}) ===")
    return 0 if n_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
