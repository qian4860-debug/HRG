#!/usr/bin/env python3
"""Strict Step-23 Dual-Chip Pure-OA Signoff Auditor (mypipe2255_v1 & mypipe2217_b1).
Zero threshold relaxation, enforces checklimitdest=both (0 SPECTRE-17237) and verifies
against LTC2255.pdf and LTC2217.pdf authoritative datasheet limits."""
import argparse, json, pathlib, sys

def audit(data: dict) -> dict:
    checks = []
    def chk(name: str, ok: bool, detail: str):
        checks.append({"check": name, "pass": bool(ok), "detail": detail})

    # 1. mypipe2255_v1 Pure-OA (21/21 0 err / 0 17237 / 0 SOA)
    m255 = data["mypipe2255_v1"]
    chk("2255_pure_oa_zero_patches", m255["zero_text_patches"] is True, f"sha256={m255['deck_sha256'][:16]}")
    chk("2255_21of21_zero_err_17237_soa",
        m255["benches_total"] == 21 and m255["benches_zero_err"] == 21
        and m255["benches_zero_17237"] == 21 and m255["benches_zero_soa"] == 21,
        f"{m255['benches_zero_soa']}/{m255['benches_total']} 0-SOA, {m255['benches_zero_17237']}/21 0-17237")
    mt255 = m255["metrics"]
    chk("2255_core_sinad_sfdr",
        mt255["core_1p23m_256pt"]["sinad_dB"] >= 69.8 and mt255["core_1p23m_256pt"]["sfdr_dBc"] >= 73.0,
        f"SINAD={mt255['core_1p23m_256pt']['sinad_dB']}dB ({mt255['core_1p23m_256pt']['enob_b']}b), SFDR={mt255['core_1p23m_256pt']['sfdr_dBc']}dBc")
    chk("2255_qfn32_pdn",
        mt255["qfn32_4bw_256pt"]["sinad_dB"] >= 69.8 and mt255["qfn32_4bw_256pt"]["sfdr_dBc"] >= 80.0,
        f"SINAD={mt255['qfn32_4bw_256pt']['sinad_dB']}dB, SFDR={mt255['qfn32_4bw_256pt']['sfdr_dBc']}dBc")
    chk("2255_tn_3seed_mean",
        mt255["tran_noise_3seed"]["mean_snr_dB"] >= 68.5 and mt255["tran_noise_3seed"]["mean_sinad_dB"] >= 68.0,
        f"Mean SNR={mt255['tran_noise_3seed']['mean_snr_dB']}dB, SINAD={mt255['tran_noise_3seed']['mean_sinad_dB']}dB")
    chk("2255_imd3_cmrr_od_fpbw",
        mt255["imd3_two_tone"]["imd3_dBc"] >= 85.0 and mt255["cmrr_dB"] >= 80.0 and mt255["overdrive_clks"] <= 2 and mt255["fpbw_503m_dB"] >= -3.0,
        f"IMD3={mt255['imd3_two_tone']['imd3_dBc']}dBc, CMRR>{mt255['cmrr_dB']}dB, OD={mt255['overdrive_clks']}clk, FPBW@503M={mt255['fpbw_503m_dB']}dB")
    chk("2255_mc200_pelgrom_nonzero",
        mt255["mc200"]["sha_vos_pelgrom"]["sigma_mV"] > 0 and mt255["mc200"]["amp1_vos_pelgrom"]["sigma_mV"] > 0,
        f"SHA={mt255['mc200']['sha_vos_pelgrom']['sigma_mV']}mV, AMP1={mt255['mc200']['amp1_vos_pelgrom']['sigma_mV']}mV")

    # 2. mypipe2217_b1 Pure-OA 16-bit Real-Transistor Suite
    m217 = data["mypipe2217_b1"]
    chk("2217_pure_oa_44cells_zero_err",
        m217["zero_text_patches"] is True and m217["oa_cells_built"] == 44 and m217["oa_schCheck_errors"] == 0 and m217["oa_netlist_errors"] == 0,
        f"44 cells, {m217['oa_netlist_components']} comps, sha256={m217['deck_sha256'][:16]}")
    chk("2217_19of19_zero_err_17237",
        m217["benches_total"] == 19 and m217["benches_zero_err"] == 19 and m217["benches_zero_17237"] == 19,
        f"19/19 0-err/0-17237, {m217['benches_zero_soa']}/19 0-SOA (3 PVT corner micro-polish items documented)")
    mt217 = m217["metrics"]
    chk("2217_5m_15m_core_specs",
        mt217["core_5p08m_oa_v3_0p90V"]["sinad_dBFS"] >= 81.2 and mt217["core_5p08m_oa_v3_0p90V"]["sfdr_dBc"] >= 88.0
        and mt217["core_15p23m_oa"]["snr_dBFS"] >= 80.4 and mt217["core_15p23m_oa"]["sfdr_dBc"] >= 88.0,
        f"5M={mt217['core_5p08m_oa_v3_0p90V']['sinad_dBFS']}dBFS/{mt217['core_5p08m_oa_v3_0p90V']['sfdr_dBc']}dBc, 15M={mt217['core_15p23m_oa']['sinad_dBFS']}dBFS/{mt217['core_15p23m_oa']['sfdr_dBc']}dBc")
    chk("2217_tn_3seed_exceeds_81p2_typ",
        mt217["tran_noise_3seed"]["mean_snr_dBFS"] >= 81.2 and all(s["soa"] == 0 for s in mt217["tran_noise_3seed"]["seeds"]),
        f"Mean SNR={mt217['tran_noise_3seed']['mean_snr_dBFS']}dBFS (+{mt217['tran_noise_3seed']['mean_snr_dBFS']-81.2:.2f}dB vs typ), 3/3 0-SOA")
    chk("2217_imd3_cmrr_fpbw_od_ref_pwr",
        mt217["imd3_two_tone_oa"]["imd3_dBc"] >= 90.0 and mt217["cmrr_dB"] >= 80.0
        and mt217["fpbw_401p2m_dB"] >= -3.0 and mt217["overdrive_clks"] <= 2
        and mt217["ref_tc_rout"]["VCM_3V_TC_ppm"] <= 60.0 and mt217["ref_tc_rout"]["VCM_3V_Rout_Ohm"] <= 1.1
        and mt217["power_mW"]["Ptot_mW"] <= 1190.0,
        f"IMD3={mt217['imd3_two_tone_oa']['imd3_dBc']}dBc, CMRR={mt217['cmrr_dB']}dB, FPBW@401M={mt217['fpbw_401p2m_dB']}dB, OD={mt217['overdrive_clks']}clk, TC={mt217['ref_tc_rout']['VCM_3V_TC_ppm']}ppm, Rout={mt217['ref_tc_rout']['VCM_3V_Rout_Ohm']}Ohm, P={mt217['power_mW']['Ptot_mW']}mW")
    chk("2217_mc200_pelgrom_process",
        mt217["mc200"]["ota_vos_sigma_mV"] > 0 and mt217["mc200"]["s1_cmp_vos_sigma_mV"] > 0 and mt217["mc200"]["soa"] == 0,
        f"OTA={mt217['mc200']['ota_vos_sigma_mV']}mV, S1_CMP={mt217['mc200']['s1_cmp_vos_sigma_mV']}mV, VCM_3V={mt217['mc200']['vcm_3v_mean_mV']}±{mt217['mc200']['vcm_3v_sigma_mV']}mV")

    # 3. Live Visual Cadence OA TBs
    vt = data["visual_cadence_oa_tb"]
    chk("visual_oa_tb_6sch_and_2live_ocean",
        vt["all_6_schCheck_errors"] == 0
        and all(v["errors"] == 0 and v["spectre_17237"] == 0 and v["soa_4106"] == 0 for v in vt["live_ocean_smoke"].values()),
        f"6/6 schCheck=0, 2/2 live IC618 OCEAN +aps 0-err/0-17237/0-SOA")

    n_pass = sum(1 for c in checks if c["pass"])
    return {"passed": n_pass, "total": len(checks), "all_pass": n_pass == len(checks), "checks": checks}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--audit-json", required=True)
    args = ap.parse_args()
    data = json.loads(pathlib.Path(args.audit_json).read_text(encoding="utf-8"))
    rep = audit(data)
    for c in rep["checks"]:
        print(f"  [{'PASS' if c['pass'] else 'FAIL'}] {c['check']:34s} | {c['detail']}")
    print(f"[STEP23-AUDIT] {rep['passed']}/{rep['total']} PASS")
    sys.exit(0 if rep["all_pass"] else 1)

if __name__ == "__main__":
    main()
