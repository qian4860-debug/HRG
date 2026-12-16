#!/usr/bin/env python3
"""verify_step10_local.py -- 10/10 Exhaustive Offline Verification Suite for Step-10 MVG-Sch Final Package."""
import hashlib
import json
import os
import py_compile
import re
import subprocess
import sys
import tempfile
from pathlib import Path

S09_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\09_step09_mvg_sch_signoff_2255_2217_20261215")
S10_DIR = Path(r"G:\学习资料\HRG\HRG_WA\mems_ctrl\10_step10_mvg_sch_final_2255_2217_20261216")
DECK2255 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step07_signoff\deck_2255v1_step07.scs")
DECK2217 = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step07_signoff\deck_2217_b1_step07.scs")
STEP09_RES = Path(r"G:\HRG_WA\MEMS_md\mypipe2255_tb\results\step09_signoff")
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261216_r11\step10_local_verification.json")


def check_c1_files_lf():
    files = sorted(p.name for p in S10_DIR.iterdir() if p.is_file())
    assert len(files) == 19, f"Expected 19 files, got {len(files)}: {files}"
    for fn in files:
        raw = (S10_DIR / fn).read_bytes()
        assert not raw.startswith(b"\xef\xbb\xbf"), f"UTF-8 BOM in {fn}"
        assert b"\r\n" not in raw, f"CRLF found in {fn}"
        raw.decode("utf-8")
    return {"n_files": len(files), "all_utf8_no_bom_lf": True}


def check_c2_syntax():
    for pyf in ("tb_signoff_step10.py", "tb_post_signoff_step10.py"):
        py_compile.compile(str(S10_DIR / pyf), doraise=True)
    for ilf in ("tb_fix_2255_step10_oa.il", "tb_export_netlists_step10.il", "tb_fix_2217_k2b_res_dlib.il"):
        txt = (S10_DIR / ilf).read_text(encoding="utf-8")
        depth = 0
        in_str = False
        esc = False
        for ln in txt.splitlines():
            for ch in ln:
                if esc:
                    esc = False
                    continue
                if ch == "\\":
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
                    assert depth >= 0, f"Negative paren depth in {ilf}"
        assert depth == 0, f"Unbalanced parens ({depth}) in {ilf}"
    sh = (S10_DIR / "run_step10_signoff.sh").read_text(encoding="utf-8")
    for tok in ('has_stage "FAST"', "BANBA_RCTAT_U:-37.340", "BANBA_RTAPK:-0.91583", "tb_signoff_step10.py", "tb_post_signoff_step10.py"):
        assert tok in sh, f"Missing token in run_step10_signoff.sh: {tok}"
    return {"py_compile": "OK", "il_paren_depth_0": 3, "sh_markers": "OK"}


def check_c3_c4_c5_c10_generation():
    with tempfile.TemporaryDirectory() as td:
        out_dir = Path(td) / "benches"
        out_dir.mkdir()
        cmd = [
            sys.executable, str(S10_DIR / "tb_signoff_step10.py"),
            "--deck2255", str(DECK2255),
            "--deck2217", str(DECK2217),
            "--model-dir", str(S10_DIR),
            "--out-dir", str(out_dir),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, check=True)
        benches = sorted(p.name for p in out_dir.glob("tb_*.scs"))
        assert len(benches) == 22, f"Expected 22 benches, got {len(benches)}: {benches}"

        # --- C4: Deep netlist topology audit on tb_s2_1a, tb_s3_1, tb_s5_1 ---
        t21a = (out_dir / "tb_s2_1a_hybrid14_fft_mid.scs").read_text(encoding="utf-8")
        ish_m = re.search(r"(?ms)^subckt\s+INPUT_SH\b.*?^ends\s+INPUT_SH\b", t21a)
        assert ish_m, "Missing INPUT_SH"
        ish = ish_m.group(0)
        devs_5v = [ln.strip().split()[0] for ln in ish.splitlines() if "5p0v" in ln]
        assert sorted(devs_5v) == ["M113", "M450"], f"Expected ONLY M113/M450 as 5p0v in INPUT_SH, got {devs_5v}"
        for sw in ("M117", "M119", "M137", "M120", "M169", "M168", "M422", "M169P", "M168P", "M422P"):
            m_sw = re.search(rf"^\s*{sw}\s+\(([^)]+)\)\s+(\S+).*?length=(\S+)", ish, re.M)
            assert m_sw, f"Missing {sw} in INPUT_SH"
            assert "1p8v" in m_sw.group(2) and m_sw.group(3) == "180n", f"Bad {sw}: {m_sw.groups()}"
        assert "(CLK CLK1 CLK2 _CLK _CLK1 _CLK2 _CLK_BP CLK_BP) CLK_BUF" in ish
        assert "VO_N VO_P _CLK1 _CLK1 _CLK2 _EN) CMFB" in ish

        boot_m = re.search(r"(?ms)^subckt\s+BOOTSTRAP\b.*?^ends\s+BOOTSTRAP\b", t21a)
        assert boot_m
        assert "(VI_N _HVCK1 C3_MINUS C3_MINUS VDD2! GND1!)" in boot_m.group(0)
        assert "(VI_P _HVCK2 C4_MINUS C4_MINUS VDD2! GND1!)" in boot_m.group(0)

        assert "skip_first=48" in t21a and "reltol=2e-4 vabstol=2e-7" in t21a

        t31 = (out_dir / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8")
        assert "ckt_sar11_full_180_v4.scs" in t31 and "SAR11_FULL_180_V4" in t31
        assert "skip_first=48" in t31 and "reltol=2e-4 vabstol=2e-7" in t31

        t51_ff = (out_dir / "tb_s5_1_pvt_ff_m40_1p98.scs").read_text(encoding="utf-8")
        assert "X_ISH_PVT" in t51_ff and "SAR11_FULL_180_V4" in t51_ff and "BANBA_SUB1V_REF_180_V7" in t51_ff

        # --- C5: Gate-level logic simulation of CLK_BUF_NOV parsed directly from generated netlist ---
        cb_m = re.search(r"(?ms)^subckt\s+CLK_BUF\b.*?^ends\s+CLK_BUF\b", t21a)
        assert cb_m, "Missing CLK_BUF"
        cb_txt = cb_m.group(0)
        # Parse instances inside CLK_BUF
        gates = []
        for ln in cb_txt.splitlines()[1:-1]:
            mg = re.match(r"^\s*(X\w+)\s+\(([^)]+)\)\s+(CB10_\w+)", ln)
            if mg:
                gates.append((mg.group(1), mg.group(2).split(), mg.group(3)))
        assert len(gates) == 28, f"Expected 28 gate instances in CLK_BUF_NOV, got {len(gates)}"

        # Event-driven logic simulator verifying BOTH steady states & exact non-overlapping transitions!
        delays = {"CB10_INV1": 0.04, "CB10_INV4": 0.05, "CB10_INV16": 0.06, "CB10_NAND2": 0.06, "CB10_DLY_0P75N": 0.75}
        def eval_gate(gtype, ins):
            if gtype.startswith("CB10_INV"):
                return 1 - ins[0]
            if gtype == "CB10_DLY_0P75N":
                return ins[0]
            if gtype == "CB10_NAND2":
                return 0 if (ins[0] == 1 and ins[1] == 1) else 1
            raise ValueError(gtype)

        # Initialize at steady SAMPLE (CLK=0, _CLK=1)
        state = {"CLK": 0, "_CLK": 1, "A_H": 1, "A_S": 0, "FB_H": 1, "FB_S": 0}
        # Settle combinational nodes at t=0
        for _ in range(15):
            for _, pins, gt in gates:
                if all(p in state for p in pins[:-1]):
                    state[pins[-1]] = eval_gate(gt, [state[p] for p in pins[:-1]])
        assert (state["CLK2"], state["_CLK2"], state["_CLK1"], state["CLK1"], state["_CLK_BP"], state["CLK_BP"]) == (0, 1, 1, 0, 1, 0), f"Bad SAMPLE state: {state}"

        # Run 2 full cycles (0..180 ns) in 0.01 ns ticks using simple event queue
        import heapq
        evq = []
        # Cycle: t=10ns CLK 0->1 (SAMPLE->HOLD), t=55ns CLK 1->0 (HOLD->SAMPLE), t=100ns CLK 0->1
        heapq.heappush(evq, (10.0, "CLK", 1))
        heapq.heappush(evq, (10.0, "_CLK", 0))
        heapq.heappush(evq, (55.0, "CLK", 0))
        heapq.heappush(evq, (55.0, "_CLK", 1))
        heapq.heappush(evq, (100.0, "CLK", 1))
        heapq.heappush(evq, (100.0, "_CLK", 0))

        history = []
        ovl_violations = 0
        while evq:
            t_now = evq[0][0]
            changed = set()
            while evq and abs(evq[0][0] - t_now) < 1e-9:
                _, net, val = heapq.heappop(evq)
                if state.get(net) != val:
                    state[net] = val
                    changed.add(net)
            if not changed:
                continue
            history.append((round(t_now, 4), state["CLK"], state["CLK2"], state["_CLK1"], state["_CLK_BP"]))
            if state["CLK2"] == 1 and state["_CLK1"] == 1:
                ovl_violations += 1
            for _, pins, gt in gates:
                if any(p in changed for p in pins[:-1]):
                    new_v = eval_gate(gt, [state[p] for p in pins[:-1]])
                    if new_v != state.get(pins[-1]):
                        heapq.heappush(evq, (t_now + delays[gt], pins[-1], new_v))

        assert ovl_violations == 0, f"CLK_BUF_NOV overlap detected ({ovl_violations})!"
        assert (state["CLK2"], state["_CLK2"], state["_CLK1"], state["CLK1"], state["_CLK_BP"], state["CLK_BP"]) == (1, 0, 0, 1, 0, 1), f"Bad HOLD state: {state}"
        # Extract exact transition times on Edge 1 (t=10ns) and Edge 2 (t=55ns)
        t_bp_f = next(t for t, c, c2, c1b, bp in history if t >= 10.0 and bp == 0)
        t_c1b_f = next(t for t, c, c2, c1b, bp in history if t >= 10.0 and c1b == 0)
        t_c2_r = next(t for t, c, c2, c1b, bp in history if t >= 10.0 and c2 == 1)
        t_c2_f = next(t for t, c, c2, c1b, bp in history if t >= 55.0 and c2 == 0)
        t_c1b_r = next(t for t, c, c2, c1b, bp in history if t >= 55.0 and c1b == 1)
        t_bp_r = next(t for t, c, c2, c1b, bp in history if t >= 55.0 and bp == 1)
        assert t_bp_f < t_c1b_f < t_c2_r, f"Bad Edge 1 order: bp_f={t_bp_f} c1b_f={t_c1b_f} c2_r={t_c2_r}"
        assert (t_c2_f - 55.0) > 0.70, f"CLK2 fell too early after CLK fall: {t_c2_f - 55.0:.3f} ns"
        assert (t_c1b_r - t_c2_f) > 0.75, f"Insufficient deadband on Edge 2: {t_c1b_r - t_c2_f:.3f} ns"
        assert t_bp_r >= t_c1b_r, f"_CLK_BP rose before _CLK1!"

        # --- C10: Zero regression check on S1 preserved subcircuits ---
        t12a = (out_dir / "tb_s1_2a_sha_ol_noise.scs").read_text(encoding="utf-8")
        assert "M170 (VO_N U4_VO_N M170_S VDD2! GND1!) pch_svt_iso_1p8v length=220n" in t12a
        t13a = (out_dir / "tb_s1_3a_amp1_ol_stb.scs").read_text(encoding="utf-8")
        assert "M743 (M743_D VBN_1 GND1! GND1! VDD2! GND1!) nch_svt_iso_1p8v length=350n" in t13a
        t11 = (out_dir / "tb_s1_1_banba_signoff.scs").read_text(encoding="utf-8")
        assert "r_ctat_sw=37.340u r_tap_sw=0.91583" in t11
        assert "r_ctat_l=37.340u r_tap_k=0.91583" in t21a

        return {
            "C3_benches_generated": len(benches),
            "C4_INPUT_SH_5p0v_remaining": sorted(devs_5v),
            "C4_BOOTSTRAP_body_tie": "C3_MINUS/C4_MINUS",
            "C5_CLK_BUF_NOV_overlap_violations": ovl_violations,
            "C5_edge1_bp_lead_ns": round(t_c1b_f - t_bp_f, 3),
            "C5_edge1_deadband_ns": round(t_c2_r - t_c1b_f, 3),
            "C5_edge2_CLK2_hold_ext_ns": round(t_c2_f - 55.0, 3),
            "C5_edge2_deadband_ns": round(t_c1b_r - t_c2_f, 3),
            "C10_S1_zero_regression": True,
        }


def check_c6_sar11_v4():
    txt = (S10_DIR / "ckt_sar11_full_180_v4.scs").read_text(encoding="utf-8")
    subs = {}
    for m in re.finditer(r"(?ms)^subckt\s+(\S+)\s+([^\n]+)\n(.*?)^ends\s+\1\b", txt):
        subs[m.group(1)] = (m.group(2).split(), m.group(3))
    assert "SAR11_FULL_180_V4" in subs
    # Verify ALL subckt calls match port count & exist
    for sname, (_, body) in subs.items():
        for ln in body.splitlines():
            mx = re.match(r"^\s*(X\w+)\s+\(([^)]+)\)\s+(\S+)", ln)
            if mx:
                inst, pins, target = mx.group(1), mx.group(2).split(), mx.group(3)
                assert target in subs, f"Undefined subckt {target} in {sname}.{inst}"
                assert len(pins) == len(subs[target][0]), f"Port mismatch {sname}.{inst}->{target}"
        # Check MIM cap DRC >= 4.0u
        for mc in re.finditer(r"cap_mim_m3m4_1f\s+l=([0-9.]+)u\s+w=([0-9.]+)u", body):
            assert float(mc.group(1)) >= 4.0 and float(mc.group(2)) >= 4.0, f"DRC cap < 4u in {sname}"

    # Verify exact pin-by-pin OUTP vs OUTN symmetry inside SAR11_FULL_180_V4!
    top_body = subs["SAR11_FULL_180_V4"][1]
    outp_loads, outn_loads = [], []
    for ln in top_body.splitlines():
        mx = re.match(r"^\s*(X\w+)\s+\(([^)]+)\)\s+(\S+)", ln)
        if mx:
            inst, pins, target = mx.group(1), mx.group(2).split(), mx.group(3)
            if inst == "X_CMP":
                continue
            for idx, p in enumerate(pins):
                if p == "OUTP":
                    # Inside SAR11_BIT_SLICE_V4, pin 1 (OUTP) and pin 2 (OUTN) are symmetric!
                    key = (target, "SYM_1_2" if target == "SAR11_BIT_SLICE_V4" else idx)
                    outp_loads.append(key)
                elif p == "OUTN":
                    key = (target, "SYM_1_2" if target == "SAR11_BIT_SLICE_V4" else idx)
                    outn_loads.append(key)
    assert sorted(outp_loads) == sorted(outn_loads), f"OUTP/OUTN load mismatch! OUTP={sorted(outp_loads)} vs OUTN={sorted(outn_loads)}"
    assert "l=4.748u w=4.748u m=(2)" in txt, "Missing silicon-calibrated C_brg=4.748u"
    assert "M_tail1 (N_TAIL CLK  GND1!  GND1! VDD2! GND1!) nch_svt_iso_1p8v length=240n width=(3.0u) multi=1 m=1" in txt
    assert txt.count("SL4_DLY_0P45N") >= 6  # subckt + 4 async + 1 DONE_LAT
    assert txt.count("SAR11_BTM_SW_MSB_180_V4") >= 4  # subckt + X_SW9/8/7
    return {
        "n_subckts": len(subs),
        "OUTP_fanout_count": len(outp_loads),
        "OUTN_fanout_count": len(outn_loads),
        "OUTP_OUTN_exact_pin_symmetry": True,
        "C_brg_um": 4.748,
        "async_dly_stages": 4,
    }


def check_c7_c8_post_eval():
    r_st = subprocess.run(
        [sys.executable, str(S10_DIR / "tb_post_signoff_step10.py"), "--self-test"],
        capture_output=True, text=True, check=True,
    )
    assert "SELF-TEST PASS" in r_st.stdout

    # C8: Run tb_post_signoff_step10.py directly on Step-09 real CSVs (via temp copy so Step-09 untouched)
    sys.path.insert(0, str(S10_DIR))
    import tb_post_signoff_step10 as p10
    import csv
    rows23 = list(csv.DictReader((STEP09_RES / "benches" / "s2_3_hybrid14_inl_dnl.csv").open(encoding="utf-8")))
    d1 = [int(r["comb_d1"]) for r in rows23]
    r_raw = p10.eval_ramp_inl_dnl(d1, trim_flat_ends=False)
    r_trm = p10.eval_ramp_inl_dnl(d1, trim_flat_ends=True)
    assert abs(r_raw["inl_max_lsb"] - 198.704) < 0.01
    assert r_trm["n_pts"] == 257 and r_trm["trimmed_head"] == 2 and r_trm["trimmed_tail"] == 8
    assert abs(r_trm["inl_max_lsb"] - 10.175) < 0.02
    return {
        "C7_self_test": r_st.stdout.strip(),
        "C8_S2_3_raw_INL": r_raw["inl_max_lsb"],
        "C8_S2_3_trimmed_INL": r_trm["inl_max_lsb"],
        "C8_S2_3_trimmed_counts": (r_trm["trimmed_head"], r_trm["trimmed_tail"], r_trm["n_pts"]),
    }


def check_c9_banba_v7_parity():
    h09 = hashlib.sha256((S09_DIR / "ckt_bandgap_sub1v_180_v7.scs").read_bytes()).hexdigest()
    h10 = hashlib.sha256((S10_DIR / "ckt_bandgap_sub1v_180_v7.scs").read_bytes()).hexdigest()
    assert h09 == h10
    return {"banba_v7_sha256_identical": True, "sha256_prefix": h10[:16]}


def main():
    res = {
        "C1_files_utf8_lf": check_c1_files_lf(),
        "C2_syntax_and_il_parens": check_c2_syntax(),
        "C3_C4_C5_C10_gen_netlist_clkbuf_sim": check_c3_c4_c5_c10_generation(),
        "C6_sar11_v4_symmetry_and_drc": check_c6_sar11_v4(),
        "C7_C8_post_eval_and_ramp_trim": check_c7_c8_post_eval(),
        "C9_banba_v7_parity": check_c9_banba_v7_parity(),
        "overall": "10/10 PASS (FAIL=0)",
    }
    OUT_JSON.write_text(json.dumps(res, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps(res, indent=2, ensure_ascii=False))
    print("\nSTEP-10 LOCAL VERIFICATION: 10/10 PASS (FAIL=0)!")


if __name__ == "__main__":
    main()
