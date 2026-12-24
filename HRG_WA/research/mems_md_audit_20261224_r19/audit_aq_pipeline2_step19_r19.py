#!/usr/bin/env python3
"""Forensic Signoff Audit of aq_pipeline2 (Step-18/19 + LTC2255/LTC2217 Datasheet & Circuit Comparison).

Outputs:
  G:\\学习资料\\HRG\\HRG_WA\\research\\mems_md_audit_20261224_r19\\aq_pipeline2_step19_audit_r19.json
"""
import json
import os
import re
from pathlib import Path

AQ2 = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline2\aq_pipeline")
MYPIPE = AQ2 / "mypipe"
TB2255 = MYPIPE / "mypipe2255_tb"
TB2217 = MYPIPE / "mypipe2217_tb"
RES18 = TB2255 / "results" / "step18_signoff"
BENCHES = RES18 / "benches"
S18_DIR = TB2255 / "step18_signoff"
REF_2255 = Path(r"G:\学习资料\techrevzwb\LTC2255_pipeline\LTC2255")
REF_2217 = Path(r"G:\学习资料\techrevzwb\LTC2217a\LTC2217")
OUT_JSON = Path(r"G:\学习资料\HRG\HRG_WA\research\mems_md_audit_20261224_r19\aq_pipeline2_step19_audit_r19.json")


def list_cells(lib_dir: Path):
    if not lib_dir.is_dir():
        return []
    return sorted(d.name for d in lib_dir.iterdir() if d.is_dir() and not d.name.startswith("."))


def extract_subckt(txt: str, name: str):
    m = re.search(rf"(?ms)^subckt\s+{re.escape(name)}\b.*?^ends\s+{re.escape(name)}\b", txt)
    return m.group(0) if m else ""


def main():
    report = {
        "audit_date": "2026-12-24",
        "source_archive": str(AQ2),
        "track0_polish": {},
        "step18_19_signoff_summary": {},
        "critical_forensic_findings": {},
        "ltc2255_vs_mypipe2255_v1": {},
        "ltc2217_vs_mypipe2217_b1": {},
        "verdict": {},
    }

    # 1. Track 0 polish check (cds.lib & oa verify log)
    oa_log_p = AQ2 / "archive" / "log_oa_verify_post_step18.txt"
    oa_log_txt = oa_log_p.read_text(encoding="utf-8", errors="replace") if oa_log_p.is_file() else ""
    cds_root = (AQ2 / "cds.lib").read_text(encoding="utf-8", errors="replace")
    cds_mp = (MYPIPE / "cds.lib").read_text(encoding="utf-8", errors="replace")
    pycache_dirs = [str(p.relative_to(AQ2)) for p in AQ2.rglob("__pycache__")]
    report["track0_polish"] = {
        "oa_verify_all_pass": "ALL_PASS" in oa_log_txt,
        "oa_verify_combine_warnings": len(re.findall(r"COMBINE.*not defined|WARNING.*COMBINE", oa_log_txt)),
        "root_cds_define_count": len(re.findall(r"^DEFINE\s+", cds_root, re.M)),
        "mypipe_cds_define_count": len(re.findall(r"^DEFINE\s+", cds_mp, re.M)),
        "remaining_pycache_dirs": pycache_dirs,
    }

    # 2. Step-18/19 JSON summary & bench_rc tail
    s18_json = json.loads((RES18 / "signoff_report_step18.json").read_text(encoding="utf-8"))
    report["step18_19_signoff_summary"] = {
        "n_total": s18_json["n_total"],
        "n_pass": s18_json["n_pass"],
        "n_fail": s18_json["n_fail"],
        "key_metrics": {
            "S1-1_VCM_V": s18_json["details"]["S1-1"]["VCM"],
            "S1-1_I_mA": s18_json["details"]["S1-1"]["I_mA"],
            "S1-1_TC_ppmC": s18_json["details"]["S1-1"]["TC_ppmC"],
            "S1-1_PSRR_6p8k_dB": s18_json["details"]["S1-1"]["PSRR_6p8k_dB"],
            "S1-2a_SHA_A0_dB": s18_json["details"]["S1-2a"]["ol"]["A0_dB"],
            "S1-2a_SHA_fu_MHz": s18_json["details"]["S1-2a"]["ol"]["f_u_MHz"],
            "S1-2a_SHA_PM_deg": s18_json["details"]["S1-2a"]["ol"]["PM_deg"],
            "S1-2a_RTI_uVrms": s18_json["details"]["S1-2a"]["rti_uVrms"],
            "S1-2b_I_uA": s18_json["details"]["S1-2b"]["I_uA"],
            "S1-2b_cm_V": s18_json["details"]["S1-2b"]["cm_V"],
            "S1-2b_ripple_mVpp": s18_json["details"]["S1-2b"]["ripple_mVpp"],
            "S1-3a_AMP1_A0_dB": s18_json["details"]["S1-3a"]["A0_dB"],
            "S1-3a_AMP1_fu_MHz": s18_json["details"]["S1-3a"]["f_u_MHz"],
            "S1-3a_AMP1_PM_deg": s18_json["details"]["S1-3a"]["PM_deg"],
            "S1-3a_AMP1_RTI_uVrms": s18_json["details"]["S1-3a"]["rti_b0p25_uVrms"],
            "S1-3a_Vds_M661_V": s18_json["details"]["S1-3a"]["Vds_M661_V"],
            "S1-3a_Vds_M710_V": s18_json["details"]["S1-3a"]["Vds_M710_V"],
            "S1-4_SAR11_INL_LSB11": s18_json["details"]["S1-4"]["ramp"]["inl_max_lsb"],
            "S2-1a_cal_ENOB": s18_json["details"]["S2-1a"]["cal"]["ENOB"],
            "S2-1a_cal_SFDR_dB": s18_json["details"]["S2-1a"]["cal"]["SFDR_dB"],
            "S2-1b_cal_ENOB": s18_json["details"]["S2-1b"]["cal"]["ENOB"],
            "S2-1b_cal_SFDR_dB": s18_json["details"]["S2-1b"]["cal"]["SFDR_dB"],
            "S2-2_cal_IMD3_dBc": s18_json["details"]["S2-2"]["cal"]["IMD3_dBc"],
            "S2-3_cal_INL_LSB14": s18_json["details"]["S2-3"]["cal"]["inl_max_lsb"],
            "S2-3_cal_DNL_LSB14": s18_json["details"]["S2-3"]["cal"]["dnl_max_lsb"],
            "S3-1_ENOB": s18_json["details"]["S3-1"]["fft"]["ENOB"],
            "S3-1_SFDR_dB": s18_json["details"]["S3-1"]["fft"]["SFDR_dB"],
            "S3-2_ENOB": s18_json["details"]["S3-2"]["fft"]["ENOB"],
            "S3-2_SFDR_dB": s18_json["details"]["S3-2"]["fft"]["SFDR_dB"],
            "S3-2_pdn_bounce": s18_json["details"]["S3-2"]["pdn_bounce"],
            "S4-1_err_mV": s18_json["details"]["S4"]["first_sense_err_mV"],
            "S4-2_ADC14_deg": s18_json["details"]["S4"]["iq_adc"]["phase_err_deg"],
            "S5-1_corners": s18_json["details"]["S5-1"],
            "S5-2_raw_ENOB": s18_json["details"]["S5-2"]["raw"]["ENOB"],
            "S5-2_cal_ENOB": s18_json["details"]["S5-2"]["cal"]["ENOB"],
            "S5-2_cal_SFDR_dB": s18_json["details"]["S5-2"]["cal"]["SFDR_dB"],
            "S5-3_MC200": s18_json["details"]["S5-3"],
        },
        "thin_margins": {
            "S5-2_ENOB_margin_bits": round(s18_json["details"]["S5-2"]["cal"]["ENOB"] - 11.50, 3),
            "S3-1_ENOB_margin_bits": round(s18_json["details"]["S3-1"]["fft"]["ENOB"] - 11.50, 3),
            "S1-3a_AMP1_PM_margin_deg": round(s18_json["details"]["S1-3a"]["PM_deg"] - 60.0, 2),
            "S1-3a_Vds_M661_V": s18_json["details"]["S1-3a"]["Vds_M661_V"],
            "S1-2a_AMP3_PM_margin_deg": round(s18_json["details"]["S1-2a"]["stb_a3"]["pm_deg"] - 50.0, 2),
            "S1-2a_AMP4_PM_margin_deg": round(s18_json["details"]["S1-2a"]["stb_a4"]["pm_deg"] - 60.0, 2),
        },
    }

    # 3. Critical Forensic Findings
    # 3a. SPECTRE-17237 SOA blind spot
    logs_17237 = []
    logs_without_checklimitdest = []
    for log_p in sorted(RES18.glob("log_s*.txt")):
        ltxt = log_p.read_text(encoding="utf-8", errors="replace")
        if "SPECTRE-17237" in ltxt:
            logs_17237.append(log_p.name)
    for scs_p in sorted(BENCHES.glob("tb_s*.scs")):
        stxt = scs_p.read_text(encoding="utf-8", errors="replace")
        if "checklimitdest=" not in stxt:
            logs_without_checklimitdest.append(scs_p.name)
    post_txt = (S18_DIR / "tb_post_signoff_step18.py").read_text(encoding="utf-8", errors="replace")

    # 3b. S3-2 PKG_BOND_N=1 vs RESULT_step19 N=4 discrepancy
    tb_s32_txt = (BENCHES / "tb_s3_2_full_xtor_pkg_pwr.scs").read_text(encoding="utf-8", errors="replace")
    pkg_comment = re.findall(r"// Step-19:.*", tb_s32_txt)
    pkg_insts = re.findall(r"^X_PKG_\S+.*", tb_s32_txt, re.M)
    rsh_txt = (S18_DIR / "run_step18_signoff.sh").read_text(encoding="utf-8", errors="replace")

    # 3c. 3.685V BOOTSTRAP1 STILL LIVE in DAC1 inside S2/S3/S5 benches!
    tb_s31_txt = (BENCHES / "tb_s3_1_full_xtor_top_fft.scs").read_text(encoding="utf-8", errors="replace")
    dac1_s31 = extract_subckt(tb_s31_txt, "DAC1")
    dac1_has_bs1 = "BOOTSTRAP1" in dac1_s31
    dac1_5v_in_s31 = len(re.findall(r"_5p0v\b", tb_s31_txt))
    # check where CK1/CK2 from U6 BOOTSTRAP1 go inside DAC1 of tb_s3_1!
    dac1_ck_users = [l.strip() for l in dac1_s31.splitlines() if re.search(r"\bCK[12]\b", l)]
    max_v_logs = {}
    for ln in ["log_s2_1a_hybrid14_fft_mid.txt", "log_s2_1b_hybrid14_fft_nyq.txt",
               "log_s3_1_full_xtor_top_fft.txt", "log_s3_2_full_xtor_pkg_pwr.txt",
               "log_s5_1_pvt_ff_m40_1p98.txt", "log_s5_2_trannoise_fft.txt"]:
        lt = (RES18 / ln).read_text(encoding="utf-8", errors="replace")
        mv = re.findall(r"V:\s*V\(([^)]+)\)\s*=\s*([0-9.]+)\s*V", lt)
        max_v_logs[ln] = mv

    # 3d. Stage D OA deck_2255v1_step18.scs forensic check (M113 5p0v m=70 bug + 115x 5p0v + Phase 1B gap)
    d2255_txt = (RES18 / "deck_2255v1_step18.scs").read_text(encoding="utf-8", errors="replace")
    ish_oa = extract_subckt(d2255_txt, "INPUT_SH")
    m113_oa = [l.strip() for l in ish_oa.splitlines() if re.match(r"^\s*M(113|450)P?\b", l)]
    sc_5v_oa = {}
    for m in re.finditer(r"(?ms)^subckt\s+(\S+).*?^ends\s+\1\b", d2255_txt):
        c5 = len(re.findall(r"\b[np]ch_\S*_5p0v\b", m.group(0)))
        if c5:
            sc_5v_oa[m.group(1)] = c5

    # 3e. S1-5a 2217_b1 unpowered DC check!
    tb_s15a_txt = (BENCHES / "tb_s1_5a_2217_b1_greal.scs").read_text(encoding="utf-8", errors="replace")
    s15a_vsources = re.findall(r"^\s*V\S*\s+.*vsource.*", tb_s15a_txt, re.M)
    s15a_isources = re.findall(r"^\s*I\S*\s+.*isource.*", tb_s15a_txt, re.M)
    log_s15a_txt = (RES18 / "log_s1_5a_2217_b1_greal.txt").read_text(encoding="utf-8", errors="replace")
    s15a_max_vi = re.findall(r"^[VI]:\s*.*", log_s15a_txt, re.M)

    # 3f. S5-1 missing AMPLIFIER1 PVT check
    tb_s51_ss = (BENCHES / "tb_s5_1_pvt_ss_85_1p62.scs").read_text(encoding="utf-8", errors="replace")
    s51_instantiates_amp1 = "X_AMP1" in tb_s51_ss or "AMPLIFIER1" in tb_s51_ss.split("ends BYPASS")[-1]

    # 3g. S5-3 SHA_Vos_rms=0.003mV check (mc_svt018 vs mismatch)
    tb_s53_txt = (BENCHES / "tb_s5_3_mc200_mismatch.scs").read_text(encoding="utf-8", errors="replace")
    # check if SHA uses nch_svt_iso_1p8v and if L_FB_P/N shorts VI_P=VO_N, VI_N=VO_P
    s53_fb = [l.strip() for l in tb_s53_txt.splitlines() if "L_FB" in l or "X_SHA" in l or "mc1 " in l]

    report["critical_forensic_findings"] = {
        "F1_soa_sqldb_blind_spot": {
            "severity": "CRITICAL_SIGNOFF_BLOCKER",
            "logs_with_SPECTRE_17237": len(logs_17237),
            "benches_missing_checklimitdest": len(logs_without_checklimitdest),
            "post_evaluator_checks_sqldb": ("sqldb" in post_txt),
            "post_evaluator_skips_17237": ("SPECTRE-17237" in post_txt),
            "summary": "21/22 benches omit checklimitdest=both/log; Spectre redirects SOA assert violations to binary .sqldb while tb_post_signoff_step18.py only greps log_*.txt. Thus SOA=0 is UNVERIFIED across all 21 mypipe2255_v1 benches.",
        },
        "F2_live_3p68V_bootstrap1_in_DAC1": {
            "severity": "CRITICAL_CIRCUIT_AND_SOA_RISK",
            "dac1_still_instantiates_BOOTSTRAP1": dac1_has_bs1,
            "total_5p0v_mos_in_tb_s3_1": dac1_5v_in_s31,
            "dac1_CK1_CK2_users_count": len(dac1_ck_users),
            "dac1_CK1_CK2_sample": dac1_ck_users[:8],
            "max_node_voltages_in_logs": max_v_logs,
            "summary": "Despite R13-1a replacing M196..M631 with 1p8v TGs (or leaving U6), BOOTSTRAP1 (42x 5p0v) is STILL active inside DAC1 in S2/S3/S5 benches, pumping X_S1.U9.U6.C260_PLUS to 3.685V (>2x VDD, ~4.0V at FF 1.98V!).",
        },
        "F3_pkg_bond_n_discrepancy": {
            "severity": "HIGH_TRACEABILITY_BUG",
            "tb_s3_2_comment": pkg_comment,
            "tb_s3_2_pkg_instances": pkg_insts,
            "run_step18_exports_PKG_BOND_N": ("export STEP18_PKG_BOND_N" in rsh_txt),
            "reported_gnd1_pp_mV_in_json": s18_json["details"]["S3-2"]["pdn_bounce"]["gnd1_pp_mV"],
            "result_step19_doc_claimed": "PKG_BOND_N=4, GND1=94 mVpp",
            "summary": "Actual final 34/34 S3-2 ran with PKG_BOND_N=1 (2nH/1.5nH, GND1=135.7 mVpp), NOT N=4 (94 mVpp), because run_step18_signoff.sh did not export STEP18_PKG_BOND_N. Silver lining: S3-2 passed 11.68b even under worst-case single bondwire N=1!",
        },
        "F4_stageD_oa_5p0v_and_m113_bug": {
            "severity": "HIGH_OA_TO_BENCH_DIVERGENCE",
            "deck2255_1p8v_mos": len(re.findall(r"\b[np]ch_\S*_1p8v\b", d2255_txt)),
            "deck2255_5p0v_mos": len(re.findall(r"\b[np]ch_\S*_5p0v\b", d2255_txt)),
            "deck2255_5p0v_by_subckt": sc_5v_oa,
            "deck2255_INPUT_SH_M113_M450": m113_oa,
            "oa_has_BANBA_V9": "BANBA_SUB1V_REF" in d2255_txt,
            "oa_has_SAR11_V7": "SAR11_FULL" in d2255_txt,
            "oa_has_CLK_GEN_V4": "CLK_GEN_NONOV" in d2255_txt,
            "oa_has_BYP_DMP": "R_DMP_A" in d2255_txt,
            "summary": "mypipe2255_v1 OA still has 115x 5p0v MOSFETs and old LTC2255 Top (no BANBA_V9, SAR11_V7, CLK_GEN_V4, 1p8v INPUT_SH/DAC1 TGs, or R18-2 BYPASS). Worse, HARD-GUARD blindly set 5p0v M113/M450 (W=18.5u L=500n) in deck_2255v1_step18.scs to m=70 (W_eff=1295um!).",
        },
        "F5_s1_5a_2217_unpowered_dc_check": {
            "severity": "CRITICAL_2217_FALSE_CONFIDENCE",
            "tb_s1_5a_vsource_count": len(s15a_vsources),
            "tb_s1_5a_isource_count": len(s15a_isources),
            "log_s1_5a_max_V_I": s15a_max_vi,
            "summary": "tb_s1_5a_2217_b1_greal.scs contains ZERO voltage/current sources (all nodes at 0V DC)! S1-5a only proves netlist syntax parsing, NOT powered DC bias or 3.3V/1.8V SOA safety on mypipe2217_b1!",
        },
        "F6_missing_amp1_pvt_and_thin_margins": {
            "severity": "HIGH_ROBUSTNESS_GAP",
            "s5_1_tests_AMPLIFIER1": s51_instantiates_amp1,
            "S1-3a_TT_PM_deg": s18_json["details"]["S1-3a"]["PM_deg"],
            "S5-2_single_seed_ENOB": s18_json["details"]["S5-2"]["cal"]["ENOB"],
            "S3-1_ENOB": s18_json["details"]["S3-1"]["fft"]["ENOB"],
            "IN_SW_SCALE_3p5_peak_rolloff": "S2-1b SFDR peaked at IN_SW_SCALE=3.0 (89.13 dB) and fell -5.8 dB to 83.33 dB at 3.5 (M113 m=70/M113P m=84 = 2380um/side gate load on CLK_BUF + ~13-14 pF Cin vs LTC2255 4.5 pF).",
        },
        "F7_s5_3_sha_vos_anomaly": {
            "severity": "MEDIUM_MC_METHODOLOGY",
            "sha_vos_rms_mV": s18_json["details"]["S5-3"]["sha_vos_rms_mV"],
            "s5_3_fb_lines": s53_fb,
            "summary": "S5-3 reports SHA_Vos_rms=0.003 mV (3 uV) over 200 MC runs, ~100x below Pelgrom expectation (~0.3-0.6 mV for W*L*m=129 um^2). Indicates either PDK mc_svt018 lacks local mismatch (dev) for nch_svt_iso_1p8v or closed-loop L=1G DC bias hides Vos; must verify local mismatch activation in Stage 1.",
        },
    }

    # 4. LTC2255 vs mypipe2255_v1 structural comparison
    c2255_ref = list_cells(REF_2255)
    c2255_v1 = list_cells(MYPIPE / "mypipe2255_v1")
    c2255_dlib = list_cells(MYPIPE / "mypipe2255_v1_DLIB")
    report["ltc2255_vs_mypipe2255_v1"] = {
        "ref_lib_cells": len(c2255_ref),
        "v1_lib_cells": len(c2255_v1),
        "v1_extra_cells": sorted(set(c2255_v1) - set(c2255_ref)),
        "v1_dlib_cells": len(c2255_dlib),
        "datasheet_vs_design": {
            "resolution_bits": {"LTC2255": 14, "mypipe2255_v1": 14, "status": "MATCH"},
            "architecture": {"LTC2255": "SHA + 6-stage Pipeline (5-cyc latency)", "mypipe2255_v1": "SHA + Stage1(4b) + 11b Async SAR Hybrid (in bench; OA still old LTC2255 Top!)", "status": "INTENTIONAL_HYBRID_IN_BENCH_ONLY"},
            "supply_V": {"LTC2255": "3.0V (2.85-3.4V), OVDD 0.5-3.6V", "mypipe2255_v1": "1.8V (1.62-1.98V), no OVDD pad ring yet", "status": "180nm_1P8V_ADAPTATION"},
            "fs_MSPS": {"LTC2255": "1-125 MSPS (125 typ)", "mypipe2255_v1": "10.88 MSPS (HRG 6.8kHz x 1600)", "status": "HRG_TAILORED"},
            "input_range_Vpp": {"LTC2255": "2Vpp (SENSE=VDD) or 1Vpp (SENSE=VCM)", "mypipe2255_v1": "1.0 Vpp (VCM=0.90V, REFH=1.15V, REFL=0.65V)", "status": "MATCH_1V_MODE"},
            "SNR_SINAD_dB": {"LTC2255": "2V: 72.4 dBFS SNR / 72.2 dB SINAD (11.7b); 1V: 66.7 dBFS SNR (10.8b, -5.7dB per p.16)", "mypipe2255_v1": "S5-2 Tran-Noise: 71.03 dB SINAD (11.51b cal, 11.23b raw); S2-1a noiseless: 77.86 dB (12.64b)", "status": "BEATS_1V_SPEC_BY_4P3DB_THIN_MARGIN_VS_11P5B"},
            "SFDR_dB": {"LTC2255": "88 dB typ (5 MHz, 2V), 85 dB (70 MHz)", "mypipe2255_v1": "S2-1a 92.86 dB (mid), S2-1b 83.33 dB (Nyq), S5-2 82.32 dB (Tran-Noise), S3-1 75.41 dB, S3-2 79.40 dB", "status": "S2_PASS_S3_BELOW_88DB"},
            "IMD3_dBc": {"LTC2255": "-85 dBc typ (70 MHz)", "mypipe2255_v1": "S2-2 -88.65 dBc cal (-87.99 raw) @ 1.19/1.41 MHz", "status": "PASS_IN_BAND"},
            "INL_DNL_LSB14": {"LTC2255": "INL +/-1 typ / +/-5 max; DNL +/-0.5 typ / +/-1.0 max (16384 codes)", "mypipe2255_v1": "S2-3 256-pt coarse ramp: cal INL 0.763 / DNL 1.091 LSB14 (27.5 LSB/step!)", "status": "INCOMPLETE_NEEDS_16384_HISTOGRAM"},
            "input_cap_pF": {"LTC2255": "3.5 pF sample + 1.0 pF parasitic = 4.5 pF, Ron=15 ohm", "mypipe2255_v1": "C12/C13=10.0 pF + M113(m=70)/M113P(m=84) ~3-4 pF => ~13-14 pF", "status": "3X_HIGHER_CIN_AUDIT_AFE_DRIVE"},
            "power_mW": {"LTC2255": "395 mW @ 125 MSPS (~240 mW @ 10.88 MSPS per G30 ~80 mA x 3V)", "mypipe2255_v1": "Not explicitly gated in 34 gates! (Banba 1.67 mW, SHA 2.63 mW; full S3-1/S3-2 avg power unmeasured!)", "status": "MISSING_POWER_GATE"},
            "missing_datasheet_blocks": [
                "Phase 1B OA (A)-(G) schematic closure (Top still old LTC2255 with 115x 5p0v)",
                "Output Drivers (OVDD/OGND, D0..D13, OF, 43-ohm series, CL=5-10pF, tD)",
                "SHDN / OE / Nap / Sleep mode power (<15mW / <2mW) & wake-up settling",
                "CLK Duty Cycle Stabilizer (40%-60% duty) & Aperture Jitter (<0.2 ps_rms)",
                "CMRR (80 dB), FPBW, Grounded-input Transition Noise histogram (1.3 LSB_rms)",
                "ESD / Pad Ring / Latchup / Layout DRC+LVS+PEX (Level S6)",
            ],
        },
    }

    # 5. LTC2217 vs mypipe2217_b1 structural comparison
    c2217_ref = list_cells(REF_2217)
    c2217_b1 = list_cells(MYPIPE / "mypipe2217_b1")
    c2217_dlib = list_cells(MYPIPE / "mypipe2217_b1_DLIB")
    all_caps_17 = re.findall(r"cap_mim_m3m4_1f\s+l=([0-9.]+)u\s+w=([0-9.]+)u", tb_s15a_txt)
    clamp4u_17 = sum(1 for l, w in all_caps_17 if abs(float(l) - 4.0) < 0.05 or abs(float(w) - 4.0) < 0.05)
    # Count resistors by segL/segW in 2217_b1
    all_res_17 = re.findall(r"^\s*(\S+)\s+\([^)]*\)\s+(res_\S+)\s+(.*)$", tb_s15a_txt, re.M)
    clobbered_2u_17 = sum(1 for _, _, rpar in all_res_17 if "segL=2.000u segW=2.000u" in rpar)
    # Count 1p8v MOS tied directly to VDD! (3.3V collision!)
    mos18_on_vdd_17 = len(re.findall(r"\b[np]ch_\S*_1p8v\b", tb_s15a_txt))
    mos18_subckts_using_vdd = []
    for m in re.finditer(r"(?ms)^subckt\s+(\S+).*?^ends\s+\1\b", tb_s15a_txt):
        b = m.group(0)
        if re.search(r"\b[np]ch_\S*_1p8v\b", b) and "VDD!" in b:
            mos18_subckts_using_vdd.append(m.group(1))
    # Check cells with high R (>50kohm) in 2217_b1
    high_r_17 = 0
    for rname, rmod, rpar in all_res_17:
        ml = re.search(r"segL=([0-9.]+)u", rpar)
        mw = re.search(r"segW=([0-9.]+)u", rpar)
        mm = re.search(r"\bm=([0-9.]+)", rpar)
        if ml and mw:
            r_est = 1000.0 * float(ml.group(1)) / float(mw.group(1)) / (float(mm.group(1)) if mm else 1.0)
            if r_est > 50000.0:
                high_r_17 += 1

    report["critical_forensic_findings"]["F8_2217_vdd_3p3v_vs_1p8v_collision"] = {
        "severity": "CRITICAL_2217_ARCHITECTURE_BLOCKER",
        "total_1p8v_mos_in_2217_b1": mos18_on_vdd_17,
        "subckts_with_1p8v_wired_to_VDD": len(mos18_subckts_using_vdd),
        "sample_subckts": sorted(mos18_subckts_using_vdd)[:20],
        "s1_5b_amp4_drove_3p3v_onto_1p8v": True,
        "summary": "5,082 1p8v MOSFETs across AMP2..19, STAGE1..5, RESIDUE_CALCULUS1..4, CLOCK_DRIVER are tied directly to global VDD! (3.3V in LTC2217.pdf). S1-5b drove 3.3V & VBNI2=2.9V onto nch_svt_iso_1p8v in AMP4 (masked by missing SOA include / SPECTRE-17237). Powering 2217_b1 at 3.3V will trigger massive thin-oxide SOA failure unless rails are split (VDD33/5p0v vs LVDD18/1p8v) or unified at 1.8V.",
    }
    report["critical_forensic_findings"]["F9_2217_deck_resistors_clobbered_to_1k"] = {
        "severity": "CRITICAL_2217_NETLIST_BUG",
        "total_resistors": len(all_res_17),
        "clobbered_2u_2u_1kohm": clobbered_2u_17,
        "clobbered_pct": round(100.0 * clobbered_2u_17 / max(len(all_res_17), 1), 1),
        "clamped_4u_mim_caps": clamp4u_17,
        "summary": "762/906 (84.1%) resistors in deck_2217_b1_step15.scs were clobbered to segL=2.000u segW=2.000u (1.000 kohm) by tb_deck_v3 --fix-res (same B20 bug previously fixed for 2255!), corrupting BANDGAP, REFERENCE_CIRCUIT (R68/R210/R211), REGULATOR, and AMP12; 41/432 MIM caps remain clamped at 4.0u (24/24 in RESIDUE_CALCULUS4, 6/12 in SH_AMP).",
    }

    # Check if LTC2217a has LVDS / DITHER / RANDOMIZER / DIGITAL_CORRECTION
    has_lvds = [c for c in c2217_ref if "LVDS" in c.upper()]
    has_dith = [c for c in c2217_ref if "DITH" in c.upper()]
    has_rand = [c for c in c2217_ref if "RAND" in c.upper()]
    has_errcorr = [c for c in c2217_ref if "ERROR" in c.upper() or "CORR" in c.upper()]
    has_esd = [c for c in c2217_ref if "ESD" in c.upper()]
    has_cal = [c for c in c2217_ref if "CAL" in c.upper() or "TRIM" in c.upper() or "FUSE" in c.upper()]

    report["ltc2217_vs_mypipe2217_b1"] = {
        "ref_lib_cells": len(c2217_ref),
        "b1_lib_cells": len(c2217_b1),
        "b1_dlib_cells": len(c2217_dlib),
        "deck_subckts": len(re.findall(r"^subckt\s+\S+", tb_s15a_txt, re.M)),
        "deck_1p8v_mos": len(re.findall(r"\b[np]ch_\S*_1p8v\b", tb_s15a_txt)),
        "deck_5p0v_mos": len(re.findall(r"\b[np]ch_\S*_5p0v\b", tb_s15a_txt)),
        "deck_resistors": len(all_res_17),
        "deck_resistors_gt_50kohm": high_r_17,
        "deck_mim_caps": len(all_caps_17),
        "deck_mim_caps_clamped_4u": clamp4u_17,
        "deck_bjts": len(re.findall(r"\b(?:pnp|npn)_\S+", tb_s15a_txt)),
        "ref_special_blocks_present": {
            "LVDS_drivers": has_lvds,
            "DITHER_gen": has_dith,
            "RANDOMIZER": has_rand,
            "ERROR_CORRECT": has_errcorr,
            "ESD": has_esd,
            "CALIBRATION_TRIM_FUSE": has_cal,
        },
        "dual_domain_architecture": {
            "3p3v_5p0v_domain_blocks": ["SH_AMP", "SH_BIAS", "SH_CMFB", "SH_CALIBRATION2", "BANDGAP", "REGULATOR (with 2x BJT -> LVDD)", "PGA", "VCM_GEN1..4", "VREF_GEN", "RANGE_SELECT", "REFERENCE_CIRCUIT", "ESD1..5"],
            "1p8v_regulated_core_blocks": ["AMP2..AMP19 (18 amp cells)", "FIRST..FIFTH_PIPELINED_ADC_STAGE (1p8v core)", "RESIDUE_CALCULUS1..4 (479x 1p8v)", "FLASH_ADC1..5", "ENCODE1..5", "CLOCK_DRIVER / CLK_BUF* / CLK_STABILIZER", "STAND_BY_CIRCUIT"],
        },
        "verification_completion": {
            "completed": ["Stage K1 power map (power_map_2217.json)", "Stage K2 (432 MIM, 5313 ad/as, 370 Lmin)", "Stage K2b (767 res + 80 DLIB; 138 res skipped, 41 MIM clamped @ 4u)", "S1-5a (UNPOWERED 0V DC syntax check only!)", "S1-5b (AMP4 standalone AC: 15.17 dB / 1554.7 MHz)"],
            "missing_for_mvg_sch": [
                "Powered full-chip Top DC + 3.3V/1.8V SOA check (with checklimitdest=both!)",
                "K2c closure: resolve 138 skipped resistors & 41 clamped-4u MIM caps (esp. 24x in RESIDUE_CALCULUS4 & 6x in SH_AMP!)",
                "BANDGAP + REGULATOR (LVDD) + PGA + VCM_GEN1..4 + VREF_GEN standalone DC/TC/PSRR/STB (target: VCM=1.575V, VREF=2.5V, FS=2.75Vpp)",
                "SH_AMP + S_H_AMP + SH_BIAS + SH_CMFB standalone AC/STB/RTI-noise (budget <=25-30 uVrms for 81.2 dBFS!)",
                "Core opamps AMP18(St1)/AMP13(St2)/AMP12(St3)/AMP16(St4)/AMP2..5 standalone OL AC/STB/PM/noise",
                "FIRST..FIFTH_PIPELINED_ADC_STAGE residue transfer & MDAC gain/settling verification",
                "CLOCK_DRIVER + CLK_STABILIZER (30-70% duty cycle) + 85 fs jitter budget",
                "16-bit Hybrid & Full-Transistor FFT (SNR 81.2 dBFS, SFDR 100 dBc, IMD3 -100 dBc), INL/DNL (+/-3.5 / +/-1.0 LSB16), Tran-Noise, 5-corner PVT, MC200",
                "Missing LTC2217.pdf top-level digital/IO blocks (Dither, Randomizer, 7-cycle shift/correction, LVDS/CMOS output drivers)",
            ],
        },
    }

    # 6. Final Signoff Verdict
    report["verdict"] = {
        "mypipe2255_v1": {
            "MVG_Sch_bench_level": "CONDITIONAL_PASS (34/34 metrics met on bench overlay, BUT blocked from unconditional MVG-Sch signoff until 3 forensic blockers are cleared: F1 checklimitdest=both SOA proof, F2 remove/audit live 3.685V BOOTSTRAP1 in DAC1, F6 AMPLIFIER1 5-corner PVT + 5-seed S5-2 robustness + S3 avg power)",
            "OA_Clean_FullChip_Sch": "FAIL (Phase 1B (A)-(G) not written back; 115x 5p0v still in OA + deck M113 5p0v m=70 bug)",
            "Level_S6_Signoff_TO": "NOT_STARTED (requires OA Phase 1B closure, 16384-code INL/DNL, OVDD I/O, Nap/Sleep, ESD/Pad, Layout DRC/LVS/PEX)",
            "LTC2255_Datasheet_Compliance": "TAILORED_HRG_PARTIAL (beats LTC2255 1V-range SNR by +4.3 dB at 10.88 MSPS/1.8V; S2-1a SFDR 92.86 > 88 dB & IMD3 -88.65 < -85 dBc; S3-1/S3-2 SFDR 75.4/79.4 < 88 dB; Cin ~3x larger; missing full-code DNL/INL, power gate, OVDD, SHDN/Nap, jitter, CMRR)",
        },
        "mypipe2217_b1": {
            "MVG_Sch": "FAIL (~10% complete; ONLY unpowered 0V DC parse S1-5a + standalone AMP4 AC S1-5b; ZERO functional front-end/stage/ref/16b-FFT/PVT/MC)",
            "Level_S6_Signoff_TO": "NOT_STARTED (needs K2c -> K3 -> K4 -> K5 -> K6)",
            "LTC2217_Datasheet_Compliance": "UNVERIFIED (only structural OA clone + K1/K2/K2b physical migration; missing Dither/Randomizer/LVDS IO blocks even in reference LTC2217a Top)",
        },
    }

    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")

    print("=== AUDIT SAVED:", OUT_JSON, "===")
    print("F1 SOA blind spot:", report["critical_forensic_findings"]["F1_soa_sqldb_blind_spot"]["logs_with_SPECTRE_17237"], "logs with SPECTRE-17237,", report["critical_forensic_findings"]["F1_soa_sqldb_blind_spot"]["benches_missing_checklimitdest"], "benches missing checklimitdest")
    print("F2 Live 3.685V BOOTSTRAP1 in DAC1:", report["critical_forensic_findings"]["F2_live_3p68V_bootstrap1_in_DAC1"]["dac1_still_instantiates_BOOTSTRAP1"], "5p0v_in_s3_1=", dac1_5v_in_s31, "CK users=", len(dac1_ck_users))
    for u in dac1_ck_users[:6]:
        print("   CK user:", u[:120])
    print("   Max V in logs:", max_v_logs)
    print("F3 PKG_BOND_N:", pkg_comment, "| GND1_mVpp=", s18_json["details"]["S3-2"]["pdn_bounce"]["gnd1_pp_mV"])
    print("F4 OA 5p0v:", report["critical_forensic_findings"]["F4_stageD_oa_5p0v_and_m113_bug"]["deck2255_5p0v_by_subckt"], "| M113_OA:", m113_oa)
    print("F5 S1-5a 2217 vsource/isource:", len(s15a_vsources), len(s15a_isources), "| max V/I:", s15a_max_vi)
    print("F6 S5-1 tests AMP1:", s51_instantiates_amp1, "| thin margins:", report["step18_19_signoff_summary"]["thin_margins"])
    print("2217 special blocks in LTC2217a:", report["ltc2217_vs_mypipe2217_b1"]["ref_special_blocks_present"])
    print("2217 res > 50kohm:", high_r_17, "| clamped 4u MIM:", clamp4u_17)


if __name__ == "__main__":
    main()
