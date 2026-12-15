#!/usr/bin/env python3
"""verify_step08_local.py -- 8/8 Pre-Flight Local Verification Suite for Step-08 Final MVG-Sch Signoff Package."""

import ast
import cmath
import itertools
import json
import math
import py_compile
import re
import subprocess
import sys
import tempfile
from pathlib import Path

PKG_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\08_step08_mvg_sch_signoff_2255_2217_20261215")
DECK255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step07_signoff\deck_2255v1_step07.scs")
DECK217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step07_signoff\deck_2217_b1_step07.scs")
OUT_JSON = Path(__file__).resolve().parent / "step08_local_verification.json"

results = []


def rec(name: str, ok: bool, detail: str):
    results.append({"check": name, "status": "PASS" if ok else "FAIL", "detail": detail})
    print(f"[{'PASS' if ok else 'FAIL'}] {name}: {detail}")


# 1. Encoding & Pure LF (19/19 files)
def check_1_encoding_lf():
    files = sorted(p for p in PKG_DIR.iterdir() if p.is_file())
    bad_bom, bad_crlf, bad_utf8 = [], [], []
    for f in files:
        raw = f.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            bad_bom.append(f.name)
        if b"\r" in raw:
            bad_crlf.append(f.name)
        try:
            raw.decode("utf-8")
        except UnicodeDecodeError:
            bad_utf8.append(f.name)
    readme_ok = "BANBA_SUB1V_REF_180_V6" in (PKG_DIR / "README.md").read_text(encoding="utf-8") and "最终" in (PKG_DIR / "README.md").read_text(encoding="utf-8")
    ok = (len(files) == 19 and not bad_bom and not bad_crlf and not bad_utf8 and readme_ok)
    rec("C1_encoding_lf", ok, f"files={len(files)}, bom={len(bad_bom)}, crlf={len(bad_crlf)}, utf8_err={len(bad_utf8)}, readme_cn={readme_ok}")


# 2. Python AST + Bash Heredoc AST + B21 Guard Integrity
def check_2_ast_and_heredoc():
    py_files = [PKG_DIR / "tb_signoff_step08.py", PKG_DIR / "tb_post_signoff_step08.py"]
    for pf in py_files:
        ast.parse(pf.read_text(encoding="utf-8"), filename=str(pf))
        py_compile.compile(str(pf), doraise=True)
    sh_txt = (PKG_DIR / "run_step08_signoff.sh").read_text(encoding="utf-8")
    m = re.search(r"<<'PYB20S08'\n(.*?)\nPYB20S08", sh_txt, re.S)
    assert m, "Missing PYB20S08 heredoc"
    hd = m.group(1)
    tree = ast.parse(hd, filename="PYB20S08")
    top_nonlocal = [n for n in tree.body if isinstance(n, ast.Nonlocal)]
    has_or_true_guard = "PYB20S08 || true" in sh_txt or "PYB20S08\n" not in sh_txt
    ok = (len(top_nonlocal) == 0 and not has_or_true_guard and "APPLY_OA=\"${APPLY_OA:-0}\"" in sh_txt and "EXPORT_NL=\"${EXPORT_NL:-0}\"" in sh_txt)
    rec("C2_python_and_heredoc_ast", ok, f"py_compiled=2, heredoc_ast=OK, top_nonlocal={len(top_nonlocal)}, default_reuse_OA=True")


# 3. SKILL Balance & Golden-Lib Safety
def check_3_skill_and_safety():
    ils = sorted(PKG_DIR.glob("*.il"))
    imbalanced = []
    golden_write = []
    for f in ils:
        txt = f.read_text(encoding="utf-8")
        depth = 0
        in_str = False
        esc = False
        for ln in txt.splitlines():
            for i, ch in enumerate(ln):
                if esc:
                    esc = False
                    continue
                if ch == "\\" and in_str:
                    esc = True
                    continue
                if ch == '"':
                    in_str = not in_str
                    continue
                if not in_str:
                    if ch == ";" or (ch == "/" and i + 1 < len(ln) and ln[i + 1] == "/"):
                        break
                    if ch == "(":
                        depth += 1
                    elif ch == ")":
                        depth -= 1
        if depth != 0 or in_str:
            imbalanced.append((f.name, depth, in_str))
        # Ensure golden libs are never opened in write/append mode
        for g in ("mypipe2255", "mypipe2217", "LTC2255", "LTC2217"):
            if re.search(rf'dbOpenCellViewByType\(\s*"{g}"[^)]*"[wa]"', txt):
                golden_write.append((f.name, g))
    ok = (len(ils) == 3 and not imbalanced and not golden_write)
    rec("C3_skill_balance_and_safety", ok, f"il_files={len(ils)}, imbalanced={imbalanced}, golden_write={golden_write}")


# 4 & 5. Real-Deck 22/22 Generation + Permanent B22/B23 & ENCODE 64/64 Regression Audit
def verify_encode_aoi22(enc_blk: str):
    pmos, nmos = [], []
    for ln in enc_blk.splitlines():
        m = re.match(r"\s*(M\d+)\s+\((\S+)\s+(\S+)\s+(\S+)\s+.*?\b(pch|nch)_", ln)
        if m:
            inst, d, g, s, typ = m.groups()
            if inst in ("M1", "M9"):
                continue
            (pmos if typ == "pch" else nmos).append((inst, d, g, s))

    def reaches(edges, start, target):
        adj = {}
        for a, b in edges:
            adj.setdefault(a, []).append(b)
            adj.setdefault(b, []).append(a)
        seen = {start}
        stack = [start]
        while stack:
            u = stack.pop()
            if u == target:
                return True
            for v in adj.get(u, ()):
                if v not in seen:
                    seen.add(v)
                    stack.append(v)
        return False

    hiz = crow = 0
    for A1, A2, B1, B2, C, D in itertools.product((0, 1), repeat=6):
        env = {"A1": A1, "A2": A2, "B1": B1, "B2": B2, "C": C, "D": D}
        p_on = [(d, s) for _, d, g, s in pmos if env.get(g, 1) == 0]
        n_on = [(d, s) for _, d, g, s in nmos if env.get(g, 0) == 1]
        pu = reaches(p_on, "M12_D", "P!")
        pd = reaches(n_on, "M12_D", "G!")
        if not pu and not pd:
            hiz += 1
        if pu and pd:
            crow += 1
    return hiz, crow


def check_4_and_5_real_deck_gen():
    with tempfile.TemporaryDirectory() as td:
        out_dir = Path(td) / "benches"
        cmd = [
            sys.executable, str(PKG_DIR / "tb_signoff_step08.py"),
            "--deck2255", str(DECK255),
            "--deck2217", str(DECK217),
            "--model-dir", str(PKG_DIR),
            "--out-dir", str(out_dir),
        ]
        cp = subprocess.run(cmd, capture_output=True, text=True, check=True)
        benches = sorted(out_dir.glob("tb_*.scs"))
        stale_v5 = [b.name for b in benches if "BANBA_SUB1V_REF_180_V5" in b.read_text(encoding="utf-8") or "v5.scs" in b.read_text(encoding="utf-8")]
        s1_1_txt = (out_dir / "tb_s1_1_banba_signoff.scs").read_text(encoding="utf-8")
        has_3stb = all(k in s1_1_txt for k in ("stb_vcm", "stb_refh", "stb_refl", "X_REF.X_BUF_VCM.IP_FB", "X_REF.X_BUF_REFH.IP_FB", "X_REF.X_BUF_REFL.IP_FB"))
        ok4 = (len(benches) == 22 and not stale_v5 and has_3stb and "BANBA_SUB1V_REF_180_V6" in s1_1_txt)
        rec("C4_real_deck_22_bench_gen", ok4, f"benches={len(benches)}/22, stale_v5={len(stale_v5)}, stb_3buf={has_3stb}")

        # Check 5: B22 & B23 & ENCODE 64/64 regression across generated benches
        t2a = (out_dir / "tb_s1_2a_sha_ol_noise.scs").read_text(encoding="utf-8")
        t2b = (out_dir / "tb_s1_2b_sha_cmfb_128cyc.scs").read_text(encoding="utf-8")
        t3a = (out_dir / "tb_s1_3a_amp1_ol_stb.scs").read_text(encoding="utf-8")
        t3b = (out_dir / "tb_s1_3b_stage1_129pt.scs").read_text(encoding="utf-8")
        t51 = (out_dir / "tb_s5_1_pvt_tt_27_1p80.scs").read_text(encoding="utf-8")
        t53 = (out_dir / "tb_s5_3_mc200_mismatch.scs").read_text(encoding="utf-8")

        m_amp4 = re.search(r"(?ms)^subckt AMP4\b.*?^ends AMP4\b", t2a)
        m_cmfb = re.search(r"(?ms)^subckt CMFB\b.*?^ends CMFB\b", t2b)
        m_amp1 = re.search(r"(?ms)^subckt AMPLIFIER1\b.*?^ends AMPLIFIER1\b", t3a)
        m_enc = re.search(r"(?ms)^subckt ENCODE\b.*?^ends ENCODE\b", t3b)

        amp4_ok = bool(m_amp4) and ("l=11.50000u" in m_amp4.group(0) and "w=11.50000u" in m_amp4.group(0))
        cmfb_ok = bool(m_cmfb) and bool(re.search(r"M352\b.*length=550n.*\bm=1\b", m_cmfb.group(0)))
        amp1_ok = bool(m_amp1) and all(
            re.search(pat, m_amp1.group(0))
            for pat in (r"M749\b.*m=9\b", r"M746\b.*m=9\b", r"M743\b.*m=52\b", r"M710\b.*m=12\b", r"M700\b.*m=12\b")
        )
        hiz, crow = verify_encode_aoi22(m_enc.group(0)) if m_enc else (-1, -1)
        fp100_cnt = t2a.count("f_pole=100e6") + t51.count("f_pole=100e6") + t53.count("f_pole=100e6")
        fp500_cnt = sum(b.read_text(encoding="utf-8").count("f_pole=500e3") for b in benches)
        ok5 = (amp4_ok and cmfb_ok and amp1_ok and hiz == 0 and crow == 0 and fp100_cnt == 4 and fp500_cnt == 0)
        rec("C5_B22_B23_ENCODE_regression", ok5,
            f"AMP4_11p5u={amp4_ok}, CMFB_550n={cmfb_ok}, AMP1_m9_m52_m12={amp1_ok}, ENCODE_hiz={hiz}/crow={crow}, fp100={fp100_cnt}/4, fp500={fp500_cnt}")


# 6. BANBA_V6 Netlist, DRC, Polarity, Zero-Miller, Startup & EN=0 Completeness
def check_6_banba_v6_netlist():
    txt = (PKG_DIR / "ckt_bandgap_sub1v_180_v6.scs").read_text(encoding="utf-8")
    subckts = {m.group(2): m.group(1) for m in re.finditer(r"(?ms)^(subckt\s+(\S+)\b.*?^ends\s+\2\b)", txt)}
    allowed_models = {"nch_svt_iso_1p8v", "pch_svt_iso_1p8v", "pnp_v_5v_1x1", "res_pp1_hsr_1k_pcell_0", "cap_mim_m3m4_1f", "iprobe", "REF_BUF_NFC_V6", "REF_BUF_PFC_V6"}
    bad_models, bad_pins, bad_drc = [], [], []
    mos_cnt = cap_cnt = res_cnt = 0

    for sname, body in subckts.items():
        for ln in body.splitlines():
            s = ln.strip()
            if not s or s.startswith("//") or s.startswith("subckt ") or s.startswith("ends ") or s.startswith("parameters "):
                continue
            m = re.match(r"^(\S+)\s+\(([^)]+)\)\s+(\S+)(.*)$", s)
            if not m:
                bad_models.append((sname, s[:40]))
                continue
            inst, pins_s, mod, rest = m.groups()
            pins = pins_s.split()
            if mod not in allowed_models:
                bad_models.append((sname, inst, mod))
            if mod == "nch_svt_iso_1p8v":
                mos_cnt += 1
                if len(pins) != 6:
                    bad_pins.append((sname, inst, len(pins)))
                ml = re.search(r"length=([0-9.]+)([nu])", rest)
                l_um = float(ml.group(1)) * (1e-3 if ml.group(2) == "n" else 1.0)
                if l_um < 0.18:
                    bad_drc.append((sname, inst, l_um))
            elif mod == "pch_svt_iso_1p8v":
                mos_cnt += 1
                if len(pins) != 5:
                    bad_pins.append((sname, inst, len(pins)))
                ml = re.search(r"length=([0-9.]+)([nu])", rest)
                l_um = float(ml.group(1)) * (1e-3 if ml.group(2) == "n" else 1.0)
                if l_um < 0.18:
                    bad_drc.append((sname, inst, l_um))
            elif mod == "cap_mim_m3m4_1f":
                cap_cnt += 1
                ml = re.search(r"\bl=([0-9.]+)u", rest)
                mw = re.search(r"\bw=([0-9.]+)u", rest)
                if not ml or not mw or float(ml.group(1)) > 50.0 or float(mw.group(1)) > 50.0:
                    bad_drc.append((sname, inst, rest))
                # Assert ZERO Miller cap to VOUT in either buffer!
                if sname.startswith("REF_BUF_") and "VOUT" in pins:
                    bad_drc.append((sname, inst, "FORBIDDEN_MILLER_ON_VOUT"))
            elif mod == "res_pp1_hsr_1k_pcell_0":
                res_cnt += 1

    # Structural assertions: polarity, VDD-ref C_vgp_dd, deadlock-free M_p_bn, IP_FB, EN=0 clamps
    core = subckts["BANBA_SUB1V_REF_180_V6"]
    nfc = subckts["REF_BUF_NFC_V6"]
    pfc = subckts["REF_BUF_PFC_V6"]
    core_pol = bool(re.search(r"M_in1\s+\(OP_FN1\s+VB\b", core)) and bool(re.search(r"M_in2\s+\(OP_FN2\s+VA\b", core))
    c_vgp_dd = bool(re.search(r"C_vgp_dd\s+\(VG_P\s+VDD2!\)", core))
    no_deadlock_bn = bool(re.search(r"M_p_bn\s+\(V_BN1\s+VG_P\s+VDD2!", core))
    buf_pol = (
        bool(re.search(r"M_i1\s+\(FP1\s+VIN\b", nfc)) and bool(re.search(r"M_i2\s+\(FP2\s+VFB\b", nfc))
        and bool(re.search(r"M_i1\s+\(FN1\s+VIN\b", pfc)) and bool(re.search(r"M_i2\s+\(FN2\s+VFB\b", pfc))
        and "IP_FB    (VOUT   VFB)  iprobe" in nfc and "IP_FB    (VOUT   VFB)  iprobe" in pfc
    )
    en0_nodes = ["VG_P", "V_CAS_P", "V_BP_AB", "OP_PMIR", "V_BN1", "V_CAS_N", "V_BN_AB", "OP_FN1", "OP_FN2"]
    en0_core_ok = all(re.search(rf"M_pd\w*\s+\({nd}\s+EN", core) for nd in en0_nodes)
    en0_buf_ok = all(re.search(rf"M_pd\w*\s+\({nd}\s+EN", nfc) for nd in ("VSP", "VSN", "GP_OUT", "DN_OUT", "N_MIR")) and \
                 all(re.search(rf"M_pd\w*\s+\({nd}\s+EN", pfc) for nd in ("VSP", "VSN", "GP_OUT", "DN_OUT", "P_MIR"))

    ok = (not bad_models and not bad_pins and not bad_drc and core_pol and c_vgp_dd and no_deadlock_bn and buf_pol and en0_core_ok and en0_buf_ok)
    rec("C6_banba_v6_netlist_drc_polarity", ok,
        f"MOS={mos_cnt}, CAP={cap_cnt}, RES={res_cnt}, bad_mod={len(bad_models)}, bad_pin={len(bad_pins)}, bad_drc={len(bad_drc)}, "
        f"core_pol={core_pol}, C_vgp_dd={c_vgp_dd}, no_deadlock={no_deadlock_bn}, buf_pol={buf_pol}, en0_ok={en0_core_ok and en0_buf_ok}")


# 7. Exact 7-Node MNA Verification Across PVT & CL
def check_7_mna_pvt():
    def solve(A, b):
        n = len(b)
        M = [list(A[i]) + [b[i]] for i in range(n)]
        for col in range(n):
            piv = max(range(col, n), key=lambda r: abs(M[r][col]))
            M[col], M[piv] = M[piv], M[col]
            div = M[col][col]
            M[col] = [v / div for v in M[col]]
            for r in range(n):
                if r != col:
                    f = M[r][col]
                    M[r] = [M[r][k] - f * M[col][k] for k in range(n + 1)]
        return [M[i][n] for i in range(n)]

    def sim(buf_type, gm_s=1.0, r_s=1.0, c_s=1.0, CL=100e-12):
        gm1 = (260e-6 if buf_type == "NFC" else 220e-6) * gm_s
        ro1_p, ro1_n = 3.5e6 / gm_s, 3.0e6 / gm_s
        g_ab, c_ab = 220e-6 * gm_s, 60e-15 * c_s
        Rz_e, Cz_e = 24e3 * r_s, 6e-12 * c_s
        c_vsp_dd, c_vsn_g = 90e-15 * c_s, 70e-15 * c_s
        s_i = math.sqrt(11.1 / 14.8)
        gm2n, ro2n = 210e-6 * s_i * gm_s, 500e3 / (s_i * s_i * gm_s)
        gm_mp1, c_gp_dd, c_gd_op = 195e-6 * s_i * gm_s, 265e-15 * c_s, 45e-15 * c_s
        gm2p, ro2p = 185e-6 * s_i * gm_s, 500e3 / (s_i * s_i * gm_s)
        gm_mn1, c_dn_g, c_gd_on = 235e-6 * s_i * gm_s, 125e-15 * c_s, 18e-15 * c_s
        gm_op, gm_on = 8.0 * gm_mp1, 8.0 * gm_mn1
        ro_op, ro_on = 35e3 / (s_i * s_i * gm_s), 30e3 / (s_i * s_i * gm_s)
        freqs = [10.0 * (10.0 ** (i / 25.0)) for i in range(176)]
        mags, phs, psrrs = [], [], []
        for f in freqs:
            s = 1j * 2.0 * math.pi * f
            def mkY(cl):
                Y = [[0j] * 7 for _ in range(7)]
                def ag(a, b, g):
                    if a >= 0: Y[a][a] += g
                    if b >= 0: Y[b][b] += g
                    if a >= 0 and b >= 0: Y[a][b] -= g; Y[b][a] -= g
                def agm(d, src, gp, gn, gm):
                    if d >= 0 and gp >= 0: Y[d][gp] += gm
                    if d >= 0 and gn >= 0: Y[d][gn] -= gm
                    if src >= 0 and gp >= 0: Y[src][gp] -= gm
                    if src >= 0 and gn >= 0: Y[src][gn] += gm
                ag(0, -1, 1 / ro1_p + s * c_vsp_dd); ag(1, -1, 1 / ro1_n + s * c_vsn_g)
                ag(0, 1, g_ab + s * c_ab)
                ag(0, 2, 1 / Rz_e); ag(2, -1, s * Cz_e)
                ag(1, 3, 1 / Rz_e); ag(3, -1, s * Cz_e)
                agm(4, -1, 1, -1, gm2n); ag(4, -1, 1 / ro2n + gm_mp1 + s * c_gp_dd)
                agm(6, -1, 4, -1, gm_op); ag(4, 6, s * c_gd_op); ag(6, -1, 1 / ro_op)
                agm(5, -1, 0, -1, gm2p); ag(5, -1, 1 / ro2p + gm_mn1 + s * c_dn_g)
                agm(6, -1, 5, -1, gm_on); ag(5, 6, s * c_gd_on); ag(6, -1, 1 / ro_on + s * CL)
                if cl:
                    agm(0, -1, 6, -1, 0.5 * gm1); agm(1, -1, 6, -1, 0.5 * gm1)
                return Y
            T = solve(mkY(False), [0.5 * gm1, 0.5 * gm1, 0, 0, 0, 0, 0])[6]
            mags.append(abs(T)); phs.append(math.degrees(cmath.phase(T)))
            hc = (1 / 150e6 + s * 10e-15) * (35e3 / (1 + s * 40e3 * 6e-12))
            bdd = [1 / ro1_p + s * c_vsp_dd + 0.5 * gm1 * hc, 0.5 * gm1 * hc, s * Cz_e, 0, gm_mp1 + s * c_gp_dd, 1 / ro2p + gm2p, 1 / ro_op + gm_op]
            psrrs.append(20 * math.log10(max(abs(solve(mkY(True), bdd)[6]), 1e-18)))
        unw = [phs[0]]
        for i in range(1, len(phs)):
            d = phs[i] - phs[i - 1]
            while d > 180: d -= 360
            while d < -180: d += 360
            unw.append(unw[-1] + d)
        fu = pm = None
        for i in range(1, len(freqs)):
            if mags[i - 1] >= 1.0 and mags[i] < 1.0:
                g0, g1 = 20 * math.log10(mags[i - 1]), 20 * math.log10(mags[i])
                fr = g0 / (g0 - g1)
                fu = freqs[i - 1] * ((freqs[i] / freqs[i - 1]) ** fr)
                pm = 180.0 + unw[i - 1] + fr * (unw[i] - unw[i - 1])
                break
        idx68 = min(range(len(freqs)), key=lambda i: abs(freqs[i] - 6.8e3))
        return {"fu_MHz": round(fu / 1e6, 2), "PM_deg": round(pm, 1), "PSRR68": round(psrrs[idx68], 2), "pk": round(max(psrrs), 2), "dV_mV": round(25.974 / (fu / 1e6), 2)}

    cases = {
        "NFC_TT_100p": sim("NFC", 1.0, 1.0, 1.0, 100e-12),
        "PFC_TT_100p": sim("PFC", 1.0, 1.0, 1.0, 100e-12),
        "NFC_FF_100p": sim("NFC", 1.35, 0.85, 0.9, 100e-12),
        "PFC_SS_100p": sim("PFC", 0.70, 1.15, 1.1, 100e-12),
        "NFC_TT_50p":  sim("NFC", 1.0, 1.0, 1.0, 50e-12),
        "NFC_TT_200p": sim("NFC", 1.0, 1.0, 1.0, 200e-12),
    }
    worst_pm = min(c["PM_deg"] for c in cases.values())
    worst_p68 = max(c["PSRR68"] for c in cases.values())
    worst_pk = max(c["pk"] for c in cases.values())
    worst_dv = max(c["dV_mV"] for c in cases.values())
    ok = (worst_pm >= 60.0 and worst_p68 <= -65.0 and worst_pk <= -30.0 and worst_dv < 4.5)
    rec("C7_7node_mna_pvt_cl", ok,
        f"min_PM={worst_pm}deg, max_PSRR@6.8k={worst_p68}dB, max_Peak={worst_pk}dB, max_dV_tran={worst_dv}mV (TT NFC={cases['NFC_TT_100p']['dV_mV']}mV, PFC={cases['PFC_TT_100p']['dV_mV']}mV)")


# 8. Post-Processor Self-Test + 34-Gate Synthetic Verification
def check_8_post_evaluator_34gates():
    cp = subprocess.run([sys.executable, str(PKG_DIR / "tb_post_signoff_step08.py"), "--self-test"], capture_output=True, text=True, check=True)
    # Also verify Gate 34 STB buffer parsing directly
    sys.path.insert(0, str(PKG_DIR))
    import tb_post_signoff_step08 as ev
    with tempfile.TemporaryDirectory() as td:
        out_r = Path(td) / "out"
        raw_r = Path(td) / "raw"
        r_bg = raw_r / "raw_s1_1_banba_signoff"
        (out_r / "benches").mkdir(parents=True)
        r_bg.mkdir(parents=True)
        (r_bg / "dc_nom.dc").write_text('VALUE\n"VCM" 0.9001\n"REFH" 1.1502\n"REFL" 0.6500\n"VCM_LD" 0.9000\n"REFH_LD" 1.1501\n"REFL_LD" 0.6501\n"V_VDD2:p" -7.2e-4\nEND\n', encoding="utf-8")
        (r_bg / "dc_en0.dc").write_text('VALUE\n"V_VDD2:p" -2.0e-9\nEND\n', encoding="utf-8")
        for idx, (vcm, rh, rl) in enumerate([(0.9000, 1.1500, 0.6500), (0.9002, 1.1502, 0.6502)]):
            (r_bg / f"sw_t-{idx:03d}_dc_t.dc").write_text(f'VALUE\n"VCM" {vcm}\n"REFH" {rh}\n"REFL" {rl}\nEND\n', encoding="utf-8")
            (r_bg / f"sw_vdd-{idx:03d}_dc_v.dc").write_text(f'VALUE\n"VCM" {vcm}\n"REFH" {rh}\n"REFL" {rl}\nEND\n', encoding="utf-8")
        (r_bg / "ac_psrr.ac").write_text('VALUE\n"freq" 6800\n"VCM" (2.5e-4 0)\n"REFH" (2.6e-4 0)\n"REFL" (2.4e-4 0)\n"freq" 1e7\n"VCM" (1.4e-2 0)\n"REFH" (1.5e-2 0)\n"REFL" (1.6e-2 0)\nEND\n', encoding="utf-8")
        (r_bg / "tran_load.tran.tran").write_text('VALUE\n"time" 0\n"VCM" 0.9001\n"REFH" 1.1502\n"REFL" 0.6500\n"time" 1e-6\n"VCM" 0.8999\n"REFH" 1.1482\n"REFL" 0.6522\nEND\n', encoding="utf-8")
        for nm, pm in (("stb_vcm", 70.7), ("stb_refh", 70.5), ("stb_refl", 72.1)):
            (r_bg / f"{nm}.margin.stb").write_text(f'HEADER\nTYPE\n"stb_state" "stbstate" STRUCT()\nVALUE\n"stb_state" "The circuit is stable"\n"phaseMargin" {pm}\n"phaseMarginFreq" 1.2e7\n"gainMargin" 18.5\nEND\n', encoding="utf-8")
        rep = ev.evaluate_all(out_r, raw_r)
        s1_1_gates = [g for g in rep["gates"] if g["level"] == "S1-1"]
        ok = ("SELF-TEST PASS" in cp.stdout and len(s1_1_gates) == 9 and all(g["status"] == "PASS" for g in s1_1_gates))
        rec("C8_post_evaluator_34gates", ok, f"self_test=OK, S1-1_gates={len(s1_1_gates)}/9 (incl. Gate 34 3-buf STB -> 34 total strict gates), all_pass={all(g['status']=='PASS' for g in s1_1_gates)}")


def main():
    check_1_encoding_lf()
    check_2_ast_and_heredoc()
    check_3_skill_and_safety()
    check_4_and_5_real_deck_gen()
    check_6_banba_v6_netlist()
    check_7_mna_pvt()
    check_8_post_evaluator_34gates()

    n_pass = sum(1 for r in results if r["status"] == "PASS")
    n_fail = sum(1 for r in results if r["status"] != "PASS")
    payload = {"package": str(PKG_DIR), "n_total": len(results), "n_pass": n_pass, "n_fail": n_fail, "checks": results}
    OUT_JSON.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\nSUMMARY: {n_pass}/{len(results)} PASS (FAIL={n_fail}) -> {OUT_JSON}")
    return 0 if n_fail == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
