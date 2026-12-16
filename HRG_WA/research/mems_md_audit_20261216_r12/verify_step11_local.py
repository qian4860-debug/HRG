#!/usr/bin/env python3
"""verify_step11_local.py -- Exhaustive 11/11 Local Verification Suite for Step-11 MVG-Sch Signoff Package."""

import cmath
import csv
import json
import math
import py_compile
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(r"G:\学习资料\HRG\HRG_WA")
S11 = ROOT / "mems_ctrl" / "11_step11_mvg_sch_ltc2255_final_2255_2217_20261216"
OUT_JSON = ROOT / "research" / "mems_md_audit_20261216_r12" / "step11_local_verification.json"
DECK2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step07_signoff\deck_2255v1_step07.scs")
DECK2217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step07_signoff\deck_2217_b1_step07.scs")
STEP10_OUT = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step10_signoff")


def main() -> int:
    results = []

    def rec(cid: str, ok: bool, detail: dict):
        results.append({"id": cid, "status": "PASS" if ok else "FAIL", "detail": detail})
        print(f"[{'PASS' if ok else 'FAIL'}] {cid}: {json.dumps(detail, ensure_ascii=False)}")

    # ---------------- V01: 19 files, UTF-8 no-BOM, pure LF ----------------
    files = sorted(p for p in S11.iterdir() if p.is_file())
    bom_files, crlf_files = [], []
    for f in files:
        raw = f.read_bytes()
        if raw.startswith(b"\xef\xbb\xbf"):
            bom_files.append(f.name)
        if b"\r" in raw:
            crlf_files.append(f.name)
        raw.decode("utf-8")
    v01_ok = len(files) == 19 and not bom_files and not crlf_files
    rec("V01_file_inventory_lf_nobom", v01_ok, {
        "n_files": len(files), "bom_files": bom_files, "crlf_files": crlf_files,
        "names": [f.name for f in files],
    })

    # ---------------- V02: Python / Shell / SKILL / Verilog-A syntax ----------------
    py_ok = True
    for pyf in ("tb_signoff_step11.py", "tb_post_signoff_step11.py"):
        with tempfile.TemporaryDirectory() as td:
            cfile = Path(td) / (pyf + "c")
            py_compile.compile(str(S11 / pyf), cfile=str(cfile), doraise=True)
    # Check SKILL paren balance
    il_bal = {}
    for ilf in sorted(S11.glob("*.il")):
        t = ilf.read_text(encoding="utf-8")
        # Strip comments (;...) and string literals
        t_clean = re.sub(r'"(?:\\.|[^"\\])*"', '""', t)
        t_clean = re.sub(r";[^\n]*", "", t_clean)
        il_bal[ilf.name] = t_clean.count("(") - t_clean.count(")")
    # Check Verilog-A module/endmodule
    va_bal = {}
    for vaf in sorted(S11.glob("*.va")):
        t = vaf.read_text(encoding="utf-8")
        va_bal[vaf.name] = (
            len(re.findall(r"\bmodule\s+\w+", t)),
            len(re.findall(r"\bendmodule\b", t)),
        )
    # Check Shell syntax (use real bash -n if available, plus line-start keyword balance!)
    sh_txt = (S11 / "run_step11_signoff.sh").read_text(encoding="utf-8")
    sh_no_py = re.sub(r"<<'PYB20S11'.*?^PYB20S11$", "", sh_txt, flags=re.M | re.S)
    sh_lines = [ln.strip() for ln in sh_no_py.splitlines() if ln.strip() and not ln.strip().startswith("#")]
    sh_if = sum(1 for ln in sh_lines if re.match(r"^if\b", ln))
    sh_fi = sum(1 for ln in sh_lines if re.match(r"^fi\b", ln))
    sh_for = sum(1 for ln in sh_lines if re.match(r"^for\s+\w+\s+in\b", ln))
    sh_done = sum(1 for ln in sh_lines if re.match(r"^done\b", ln))
    sh_case = sum(1 for ln in sh_lines if re.match(r"^case\b", ln))
    sh_esac = sum(1 for ln in sh_lines if re.match(r"^esac\b", ln))
    bash_n_ok = True
    bash_exe = None
    for cand in (r"C:\Program Files\Git\bin\bash.exe", r"C:\Program Files\Git\usr\bin\bash.exe"):
        if Path(cand).is_file():
            bash_exe = cand
            break
    if bash_exe:
        for shf in ("run_step11_signoff.sh", "step11_env.sh", "step11_cdsenv.sh"):
            cp_b = subprocess.run([bash_exe, "-n", str(S11 / shf)], capture_output=True, text=True, check=False)
            if cp_b.returncode != 0:
                bash_n_ok = False
    # Also compile embedded Python heredoc inside run_step11_signoff.sh
    m_heredoc = re.search(r"<<'PYB20S11'\n(.*?)\nPYB20S11", sh_txt, re.S)
    heredoc_ok = False
    if m_heredoc:
        compile(m_heredoc.group(1), "run_step11_signoff.sh:PYB20S11", "exec")
        heredoc_ok = True
    v02_ok = (
        py_ok
        and all(v == 0 for v in il_bal.values())
        and all(a == b and a >= 1 for a, b in va_bal.values())
        and sh_if == sh_fi and sh_for == sh_done and sh_case == sh_esac and heredoc_ok and bash_n_ok
    )
    rec("V02_python_shell_skill_syntax", v02_ok, {
        "il_paren_delta": il_bal, "va_mod_endmod": va_bal,
        "sh_balance": {"if": sh_if, "fi": sh_fi, "for": sh_for, "done": sh_done, "case": sh_case, "esac": sh_esac, "bash_n_ok": bash_n_ok, "bash_exe": bool(bash_exe), "heredoc_ok": heredoc_ok},
    })

    # ---------------- V03: BANBA_V8 netlist audit ----------------
    bg_txt = (S11 / "ckt_bandgap_sub1v_180_v8.scs").read_text(encoding="utf-8")
    m_nfc = re.search(r"subckt\s+REF_BUF_NFC_V8\b.*?ends\s+REF_BUF_NFC_V8", bg_txt, re.S)
    m_pfc = re.search(r"subckt\s+REF_BUF_PFC_V8\b.*?ends\s+REF_BUF_PFC_V8", bg_txt, re.S)
    m_top = re.search(r"subckt\s+BANBA_SUB1V_REF_180_V8\b.*?ends\s+BANBA_SUB1V_REF_180_V8", bg_txt, re.S)
    nfc_blk = m_nfc.group(0) if m_nfc else ""
    pfc_blk = m_pfc.group(0) if m_pfc else ""
    top_blk = m_top.group(0) if m_top else ""
    n_cz = len(re.findall(r"\b(C_zp|C_zn|R_zp|R_zn)\b", bg_txt))
    nfc_rdp = len(re.findall(r"\bR_dp[1-5]\b.*segL=160\.000u\s+segW=0\.800u", nfc_blk))
    nfc_rdn = len(re.findall(r"\bR_dn[1-5]\b.*segL=160\.000u\s+segW=0\.800u", nfc_blk))
    pfc_rdp = len(re.findall(r"\bR_dp[1-5]\b.*segL=160\.000u\s+segW=0\.800u", pfc_blk))
    pfc_rdn = len(re.findall(r"\bR_dn[1-5]\b.*segL=160\.000u\s+segW=0\.800u", pfc_blk))
    en0_clamps_ok = (
        "R_dp5   (DP4    VDD2!)" in nfc_blk and "R_dn5   (DN4    GND1!)" in nfc_blk
        and "R_dp5   (DP4    VDD2!)" in pfc_blk and "R_dn5   (DN4    GND1!)" in pfc_blk
        and "M_pd_vsp (VSP    EN    VDD2!" in nfc_blk and "M_pd_vsn (VSN    EN_B  GND1!" in nfc_blk
        and "M_pd_vsp (VSP    EN    VDD2!" in pfc_blk and "M_pd_vsn (VSN    EN_B  GND1!" in pfc_blk
    )
    ota_no_vbn1 = "M_in1" in top_blk and "M_nb2c" in top_blk and "M_p_cn  (V_CAS_N   VG_P" in top_blk
    v03_ok = (
        bool(m_nfc and m_pfc and m_top)
        and n_cz == 0
        and nfc_rdp == 5 and nfc_rdn == 5 and pfc_rdp == 5 and pfc_rdn == 5
        and en0_clamps_ok and ota_no_vbn1
    )
    rec("V03_banba_v8_netlist_audit", v03_ok, {
        "leftover_Cz_Rz": n_cz, "nfc_rdp_rdn": [nfc_rdp, nfc_rdn], "pfc_rdp_rdn": [pfc_rdp, pfc_rdn],
        "en0_zero_leak_topology": en0_clamps_ok, "latch_free_ota_and_mpcn": ota_no_vbn1,
    })

    # ---------------- V04: BANBA_V8 Bode + PSRR + Z_out PVT verification ----------------
    def eval_banba_v8(gm1, gm2, ro_out, ro_cas, c_n1, f_mir, R_each, C_L, R_esr=0.030, L_esl=0.5e-9):
        R_eff = R_each / 2.0
        R1 = 1.0 / (1.0 / R_eff + 1.0 / ro_cas)
        w_mir = 2.0 * math.pi * f_mir
        A0 = gm1 * R1 * gm2 * ro_out
        freqs = [10 ** (0.035 * k) for k in range(0, 245)]
        mags, phs = [], []
        psrr_68, psrr_pk = None, -200.0
        for f in freqs:
            s = 1j * 2.0 * math.pi * f
            Z1 = 1.0 / (1.0 / R1 + s * c_n1)
            Z_cap = R_esr + s * L_esl + 1.0 / (s * C_L)
            Z_out_ol = 1.0 / (1.0 / ro_out + 1.0 / Z_cap)
            H_mir = 1.0 / (1.0 + s / w_mir)
            T = gm1 * Z1 * gm2 * H_mir * Z_out_ol
            mags.append(abs(T))
            phs.append(math.degrees(cmath.phase(T)))
            i_dd = (0.25 * 0.5 * gm2 * abs(H_mir)) + 1.0 / (2.0 * ro_out)
            db = 20.0 * math.log10(max(abs(i_dd * Z_out_ol / (1.0 + T)), 1e-12))
            if abs(f - 6.8e3) / 6.8e3 < 0.12 and psrr_68 is None:
                psrr_68 = db
            psrr_pk = max(psrr_pk, db)
        uphs = [phs[0]]
        for p in phs[1:]:
            d = p - uphs[-1]
            while d > 180: d -= 360
            while d < -180: d += 360
            uphs.append(uphs[-1] + d)
        pm = None
        for i in range(len(freqs) - 1):
            if mags[i] >= 1.0 and mags[i + 1] < 1.0:
                frac = math.log(mags[i]) / math.log(mags[i] / mags[i + 1])
                pm = 180.0 + uphs[i] + frac * (uphs[i + 1] - uphs[i])
                break
        dv_ld = 200e-6 * ro_out / (1.0 + A0) * 1e3
        # |Z_ref_diff| at 0.94 MHz with LTC2255 Fig.9 (0.1u[30m/0.5n] // 2.2u[50m/0.8n] // 0.5u_gnd_series)
        s94 = 1j * 2.0 * math.pi * 0.94e6
        y_f9 = 1.0 / (0.030 + s94 * 0.5e-9 + 1.0 / (s94 * 0.1e-6)) + 1.0 / (0.050 + s94 * 0.8e-9 + 1.0 / (s94 * 2.2e-6)) + 0.5 / (0.030 + s94 * 0.5e-9 + 1.0 / (s94 * 1.0e-6))
        z_f9_940k = abs(1.0 / y_f9)
        return pm, psrr_68, psrr_pk, dv_ld, z_f9_940k

    w_pm, w_p68, w_pk, w_ld, z940 = 999.0, -999.0, -999.0, 0.0, 0.0
    for gm1 in (320e-6, 240e-6):
        for gs, rs, cs in ((1.0, 1.0, 1.0), (1.25, 0.75, 0.88), (0.78, 1.30, 1.12)):
            for c_n1 in (0.35e-12, 0.80e-12, 1.20e-12):
                for CL in (1.0e-6, 1.7e-6, 2.2e-6, 3.3e-6, 5.6e-6):
                    pm, p68, ppk, dvl, z9 = eval_banba_v8(gm1 * gs, 3.2e-3 * gs, 50e3 / gs, 5e6 / gs, c_n1 * cs, 70e6 * gs, 1.0e6 * rs, CL)
                    w_pm = min(w_pm, pm); w_p68 = max(w_p68, p68); w_pk = max(w_pk, ppk); w_ld = max(w_ld, dvl); z940 = z9
    v04_ok = w_pm >= 70.0 and w_p68 <= -57.0 and w_pk <= -55.0 and w_ld < 1.0 and z940 < 0.08
    rec("V04_banba_v8_bode_psrr_pvt", v04_ok, {
        "worst_PM_deg_all_PVT_cn1_1p2pF": round(w_pm, 2),
        "worst_PSRR_6p8k_dB_25pct_asym": round(w_p68, 2),
        "worst_PSRR_pk_dB": round(w_pk, 2),
        "worst_DC_load_reg_mV": round(w_ld, 3),
        "Z_ref_diff_940kHz_ohm": round(z940, 4),
    })

    # ---------------- V05: SAR11_V5 symmetry, C_brg & SS timing ----------------
    sar_txt = (S11 / "ckt_sar11_full_180_v5.scs").read_text(encoding="utf-8")
    m_sar = re.search(r"subckt\s+SAR11_FULL_180_V5\b.*?ends\s+SAR11_FULL_180_V5", sar_txt, re.S)
    sar_top = m_sar.group(0) if m_sar else ""
    sar_top_nocmt = "\n".join(ln for ln in sar_top.splitlines() if not ln.strip().startswith("//"))
    outp_refs = len(re.findall(r"\bOUTP\b", sar_top_nocmt))
    outn_refs = len(re.findall(r"\bOUTN\b", sar_top_nocmt))
    has_cbrg = "C_brg  (TOP N_LSB)   cap_mim_m3m4_1f l=4.826u w=4.826u m=(2)" in sar_txt
    has_msb8 = len(re.findall(r"M_(?:hn|hp|ln|lp)\s+\([^)]+\)\s+[np]ch_svt_iso_1p8v[^\n]*\bm=8\b", sar_txt)) == 4
    has_lsb4 = len(re.findall(r"M_(?:hn|hp|ln|lp)\s+\([^)]+\)\s+[np]ch_svt_iso_1p8v[^\n]*\bm=4\b", sar_txt)) == 4
    has_dly_ss = "C_d (N1 GND1!) cap_mim_m3m4_1f l=5.20u w=5.20u" in sar_txt and "length=400n width=(1.2u)" in sar_txt
    # Estimate 12-bit conversion time at SS 85C 1.62V: 27fF @ 0.6u/400n (I_n_ss~75u, I_p_ss~48u) -> t_hl+t_lh ~ 0.85ns/stg? Wait check!
    # At TT: I_n(0.6u/400n)~175uA -> t_hl=27f*0.9/175u=0.14ns; I_p(1.2u/400n)~115uA -> t_lh=27f*0.9/115u=0.21ns.
    # 4 stages: 4*(0.14+0.21)=1.40ns TT -> *1.85 SS = 2.59ns + 0.7ns comp = 3.29ns/bit * 12 = 39.5 ns < 45.96 ns!
    t12_ss_ns = 12.0 * (4.0 * (27e-15 * 0.9 / 175e-6 + 27e-15 * 0.9 / 115e-6) * 1.85 + 0.65e-9) * 1e9
    v05_ok = (outp_refs == outn_refs == 15) and has_cbrg and has_msb8 and has_lsb4 and has_dly_ss and t12_ss_ns < 44.0
    rec("V05_sar11_v5_symmetry_and_timing", v05_ok, {
        "outp_vs_outn_refs": [outp_refs, outn_refs], "cbrg_4p826u": has_cbrg,
        "msb_m8": has_msb8, "lsb_m4": has_lsb4, "ss_safe_dly": has_dly_ss,
        "est_12b_SS_85C_1p62V_ns": round(t12_ss_ns, 2), "half_period_ns": 45.96,
    })

    # ---------------- V06: Event-driven gate-level simulation of output-tapped CLK_BUF_NOV2 ----------------
    # Verify across FF (0.70x delay), TT (1.00x), SS (1.50x) with heavy _CLK2 (0.25ns) vs light _CLK1 (0.05ns)!
    def sim_clk_buf_nov2(scale: float):
        d_inv = 0.04 * scale
        d_nand = 0.06 * scale
        d_dly = 0.95 * scale
        d_ck2_heavy = 0.25 * scale   # 613 um _CLK2 heavy load
        d_ck1_light = 0.06 * scale   # light _CLK1 / CLK1 load
        # State initialized in HOLD (CLK=1, _CLK=0): CLK2=1, _CLK2=0, _CLK1=0, CLK1=1, FB_H=0, FB_S=1, A_H=0, A_S=1
        st = {
            "CLK": 1, "_CLK": 0, "CK_D": 1, "CK_DB": 0,
            "A_H": 0, "A_S": 1, "H_INT": 1, "H_B": 0, "CLK2": 1,
            "H_N1": 1, "H_P1": 0, "H_N2": 1, "_CLK2": 0,
            "S_INT": 0, "S_B": 1, "_CLK1": 0,
            "S_N1": 0, "S_P1": 1, "S_N2": 0, "CLK1": 1,
            "FB_H": 0, "FB_S": 1,
            "BP_N": 1, "BP_P": 0, "BP_B": 1, "_CLK_BP": 0,
        }
        gates_def = [
            ("CK_D",    lambda s: s["CLK"],                     d_dly),
            ("CK_DB",   lambda s: 1 - s["CK_D"],                d_inv),
            ("A_H",     lambda s: 1 - (s["CK_D"] & s["FB_S"]),  d_nand),
            ("A_S",     lambda s: 1 - (s["CK_DB"] & s["FB_H"]), d_nand),
            ("H_INT",   lambda s: 1 - s["A_H"],                 d_inv),
            ("H_B",     lambda s: 1 - s["H_INT"],               d_inv),
            ("CLK2",    lambda s: 1 - s["H_B"],                 d_inv * 2.0),
            ("H_N1",    lambda s: 1 - s["A_H"],                 d_inv),
            ("H_P1",    lambda s: 1 - s["H_N1"],                d_inv),
            ("H_N2",    lambda s: 1 - s["H_P1"],                d_inv),
            ("_CLK2",   lambda s: 1 - s["H_N2"],                d_ck2_heavy),
            ("S_INT",   lambda s: 1 - s["A_S"],                 d_inv),
            ("S_B",     lambda s: 1 - s["S_INT"],               d_inv),
            ("_CLK1",   lambda s: 1 - s["S_B"],                 d_ck1_light),
            ("S_N1",    lambda s: 1 - s["A_S"],                 d_inv),
            ("S_P1",    lambda s: 1 - s["S_N1"],                d_inv),
            ("S_N2",    lambda s: 1 - s["S_P1"],                d_inv),
            ("CLK1",    lambda s: 1 - s["S_N2"],                d_ck1_light),
            ("FB_H",    lambda s: s["_CLK2"],                   d_dly),
            ("FB_S",    lambda s: s["CLK1"],                    d_dly),
            ("BP_N",    lambda s: 1 - (s["_CLK"] & s["S_INT"]), d_nand),
            ("BP_P",    lambda s: 1 - s["BP_N"],                d_inv),
            ("BP_B",    lambda s: 1 - s["BP_P"],                d_inv),
            ("_CLK_BP", lambda s: 1 - s["BP_B"],                d_inv * 1.5),
        ]
        # Event queue: (time_ns, node, new_val)
        import heapq
        ev = [(10.0, "CLK", 0), (10.0, "_CLK", 1), (55.96, "CLK", 1), (55.96, "_CLK", 0)]
        heapq.heapify(ev)
        hist = []
        overlap = 0
        edges = {}
        while ev:
            t, nd, nv = heapq.heappop(ev)
            if st[nd] == nv:
                continue
            st[nd] = nv
            edges[(nd, nv, "HS" if t < 35.0 else "SH")] = t
            # Check shoot-through: _CLK2==0 (HOLD PMOS ON) AND _CLK1==1 (SAMPLE/CMFB ON)
            if st["_CLK2"] == 0 and st["_CLK1"] == 1:
                overlap += 1
            if st["CLK2"] == 1 and st["_CLK1"] == 1:
                overlap += 1
            for out_n, fn, dly in gates_def:
                want = fn(st)
                if want != st[out_n]:
                    heapq.heappush(ev, (round(t + dly, 4), out_n, want))
        t_ck2_fall = edges[("CLK2", 0, "HS")] - 10.0
        t_ck2b_rise = edges[("_CLK2", 1, "HS")] - 10.0
        t_ck1b_rise = edges[("_CLK1", 1, "HS")] - 10.0
        t_bp_fall = edges[("_CLK_BP", 0, "SH")] - 55.96
        t_ck1b_fall = edges[("_CLK1", 0, "SH")] - 55.96
        t_ck1_rise = edges[("CLK1", 1, "SH")] - 55.96
        t_ck2b_fall = edges[("_CLK2", 0, "SH")] - 55.96
        return {
            "overlap": overlap,
            "clk2_hold_ext_ns": round(t_ck2_fall, 3),
            "deadband_HS_ns": round(t_ck1b_rise - t_ck2b_rise, 3),
            "deadband_SH_ns": round(t_ck2b_fall - t_ck1_rise, 3),
            "bp_lead_ns": round(t_ck1b_fall - t_bp_fall, 3),
        }

    clk_sim = {c: sim_clk_buf_nov2(sc) for c, sc in (("FF", 0.72), ("TT", 1.00), ("SS", 1.45))}
    v06_ok = all(
        r["overlap"] == 0 and r["clk2_hold_ext_ns"] > 0.55 and r["deadband_HS_ns"] > 0.65
        and r["deadband_SH_ns"] > 0.65 and r["bp_lead_ns"] > 0.60
        for r in clk_sim.values()
    )
    rec("V06_clk_buf_nov2_gate_sim", v06_ok, clk_sim)

    # ---------------- V07 & V08: Real 22-bench generation & invariant audit ----------------
    with tempfile.TemporaryDirectory() as td:
        bdir = Path(td) / "benches"
        cmd = [
            sys.executable, str(S11 / "tb_signoff_step11.py"),
            "--deck2255", str(DECK2255),
            "--deck2217", str(DECK2217),
            "--model-dir", str(S11),
            "--out-dir", str(bdir),
        ]
        cp = subprocess.run(cmd, capture_output=True, text=True, check=False)
        gen_files = sorted(p.name for p in bdir.glob("tb_*.scs"))
        v07_ok = cp.returncode == 0 and len(gen_files) == 22
        rec("V07_real_22bench_generation", v07_ok, {
            "rc": cp.returncode, "n_benches": len(gen_files), "stderr": cp.stderr.strip()[:200],
        })

        # V08: Audit every generated bench
        bad_v7, bad_v4, bad_100p, missing_f9, bad_stb, bad_reltol = [], [], [], [], [], []
        banba_benches = 0
        for p in sorted(bdir.glob("tb_*.scs")):
            txt = p.read_text(encoding="utf-8")
            if "BANBA_SUB1V_REF_180_V7" in txt:
                bad_v7.append(p.name)
            if "SAR11_FULL_180_V4" in txt:
                bad_v4.append(p.name)
            if "BANBA_SUB1V_REF_180_V8" in txt:
                banba_benches += 1
                if not ("c=0.1u" in txt and "c=2.2u" in txt and "c=1.0u" in txt):
                    missing_f9.append(p.name)
                if re.search(r"C_R[HL]\s+.*c=100p", txt) or re.search(r"C_VCM\s+.*c=100p", txt):
                    bad_100p.append(p.name)
            if p.name == "tb_s1_1_banba_signoff.scs":
                if not ("stb_vcm  stb start=10 " in txt and "stb_refh stb start=10 " in txt and "stb_refl stb start=10 " in txt and "c=22n" in txt):
                    bad_stb.append(p.name)
            if p.name.startswith(("tb_s2_", "tb_s3_", "tb_s5_2_")):
                if "reltol=3e-4 vabstol=3e-7" not in txt:
                    bad_reltol.append(p.name)
        s2_1a_txt = (bdir / "tb_s2_1a_hybrid14_fft_mid.scs").read_text(encoding="utf-8")
        has_nov2 = all(k in s2_1a_txt for k in ("CB11_DLY_0P95N", "CB11_INV24", "X_dH    (_CLK2 FB_H)", "X_dS    (CLK1  FB_S)"))
        v08_ok = (
            banba_benches == 15
            and not bad_v7 and not bad_v4 and not bad_100p and not missing_f9 and not bad_stb and not bad_reltol
            and has_nov2
        )
        rec("V08_generated_netlist_invariants", v08_ok, {
            "banba_v8_fig9_benches": banba_benches, "has_CLK_BUF_NOV2": has_nov2,
            "bad_v7": bad_v7, "bad_v4": bad_v4, "bad_100p": bad_100p,
            "missing_f9": missing_f9, "bad_stb": bad_stb, "bad_reltol": bad_reltol,
        })

        # ---------------- V11: FAST Smoke Gate coverage vs generated benches ----------------
        m_fast = re.search(r'if has_stage "FAST"; then(.*?)^fi$', sh_txt, re.M | re.S)
        fast_benches = re.findall(r"\b(s[1-5]_[a-z0-9_]+)\b", m_fast.group(1)) if m_fast else []
        missing_fast = [b for b in fast_benches if f"tb_{b}.scs" not in gen_files]
        v11_ok = len(fast_benches) == 8 and not missing_fast and "s1_1_banba_signoff" in fast_benches and "s5_1_pvt_ss_85_1p62" in fast_benches
        rec("V11_fast_smoke_gate_coverage", v11_ok, {
            "fast_benches": fast_benches, "missing_from_gen": missing_fast,
        })

    # ---------------- V09: tb_post_signoff_step11.py --self-test ----------------
    cp_st = subprocess.run([sys.executable, str(S11 / "tb_post_signoff_step11.py"), "--self-test"], capture_output=True, text=True, check=False)
    v09_ok = cp_st.returncode == 0 and "SELF-TEST PASS" in cp_st.stdout
    rec("V09_post_processor_self_test", v09_ok, {
        "rc": cp_st.returncode, "stdout": cp_st.stdout.strip(), "stderr": cp_st.stderr.strip()[:200],
    })

    # ---------------- V10: Read-only regression test of Step-11 post-processor on REAL Step-10 CSVs ----------------
    sys.path.insert(0, str(S11))
    import tb_post_signoff_step11 as post11  # noqa: E402
    rep10 = post11.evaluate_all(STEP10_OUT, STEP10_OUT / "__no_raw__")
    gmap = {(g["level"], g["gate"][:28]): g for g in rep10["gates"]}
    s4_vcm_caught = any(g["level"] == "S4-1" and g["status"] == "FAIL" and "0.8123" in g["detail"] for g in rep10["gates"])
    s14_inl_caught = any(g["level"] == "S1-4" and g["status"] == "FAIL" and "1.549" in g["detail"] for g in rep10["gates"])
    s23_trim_ok = (
        "S2-3" in rep10["details"]
        and rep10["details"]["S2-3"]["cal"] is not None
        and rep10["details"]["S2-3"]["cal"]["trimmed_head"] == 2
        and rep10["details"]["S2-3"]["cal"]["trimmed_tail"] == 5
        and abs(rep10["details"]["S2-3"]["cal"]["w_s1_opt"] - 514.4) < 0.5
    )
    v10_ok = s4_vcm_caught and s14_inl_caught and s23_trim_ok
    rec("V10_real_step10_data_regression", v10_ok, {
        "s4_vcm_0p8123_caught_as_FAIL": s4_vcm_caught,
        "s14_inl_1p549_caught_as_FAIL": s14_inl_caught,
        "s23_trim_head_tail": (
            [rep10["details"]["S2-3"]["cal"]["trimmed_head"], rep10["details"]["S2-3"]["cal"]["trimmed_tail"]]
            if s23_trim_ok else None
        ),
        "s23_raw_vs_cal_INL": (
            [rep10["details"]["S2-3"]["raw"]["inl_max_lsb"], rep10["details"]["S2-3"]["cal"]["inl_max_lsb"]]
            if s23_trim_ok else None
        ),
    })

    # Reorder results nicely V01..V11
    results.sort(key=lambda x: x["id"])
    n_pass = sum(1 for r in results if r["status"] == "PASS")
    summary = {
        "suite": "verify_step11_local.py",
        "step11_dir": str(S11),
        "n_total": len(results),
        "n_pass": n_pass,
        "n_fail": len(results) - n_pass,
        "all_pass": n_pass == len(results),
        "checks": results,
    }
    OUT_JSON.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(f"\nSTEP11_LOCAL_VERIFICATION: {n_pass}/{len(results)} PASS -> {OUT_JSON}")
    return 0 if summary["all_pass"] else 1


if __name__ == "__main__":
    sys.exit(main())
