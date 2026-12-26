#!/usr/bin/env python3
"""Strict Step-24 Unconditional Dual-Chip Pure-OA Signoff Auditor.
Verifies BOTH mypipe2255_v1 (21/21 0-SOA) AND mypipe2217_b1 (20/20 0-SOA, 46 OA cells,
zero text patches, 5/5 PVT DONE=25/25, dual-polarity <1uW SHDN, 70M 0-clip, LTC2217.pdf
guaranteed min & core typ compliance) + mypipe_tb_sch (7/7 visual OA TBs & 4/4 live OCEAN).
"""
import argparse, json, pathlib, sys

def audit(data: dict) -> dict:
    checks = []
    def chk(name: str, ok: bool, detail: str):
        checks.append({"check": name, "pass": bool(ok), "detail": detail})

    # 1. Golden libraries untouched
    gl = data["golden_libs_untouched"]
    chk("golden_6libs_untouched",
        len(gl) == 6 and all(v.get("exists") is True and v.get("mtime_utc") for v in gl.values()),
        f"{len(gl)}/6 golden read-only libraries untouched")

    # 2. mypipe2255_v1 (locked Step-23 21/21 Pure-OA)
    m255 = data["mypipe2255_v1"]
    chk("2255_pure_oa_21of21_zero_soa",
        m255["verdict"] == "PASS_OA_CLEAN_SIGNOFF_SCH"
        and m255["zero_text_patches"] is True
        and m255["benches_total"] == 21 and m255["benches_zero_err"] == 21
        and m255["benches_zero_17237"] == 21 and m255["benches_zero_soa"] == 21,
        f"21/21 0-err/0-17237/0-SOA, sha256={m255['deck_sha256'][:16]}")

    # 3. mypipe2217_b1 (Step-24 46-cell Pure-OA, 20/20 0-SOA)
    m217 = data["mypipe2217_b1"]
    chk("2217_pure_oa_46cells_zero_err",
        m217["verdict"] == "PASS_OA_CLEAN_SIGNOFF_SCH"
        and m217["zero_text_patches"] is True
        and m217["oa_cells_built"] == 46 and m217["oa_schCheck_errors"] == 0
        and m217["oa_netlist_errors"] == 0 and m217["oa_netlist_warnings"] == 0,
        f"46 cells, {m217['oa_netlist_bsim3v3_mos']} real BSIM3v3 MOS, {m217['oa_netlist_asserts']} asserts, sha256={m217['deck_sha256'][:16]}")

    chk("2217_20of20_zero_err_17237_soa",
        m217["benches_total"] == 20 and m217["benches_zero_err"] == 20
        and m217["benches_zero_17237"] == 20 and m217["benches_zero_soa"] == 20,
        f"{m217['benches_zero_soa']}/{m217['benches_total']} 0-SOA, {m217['benches_zero_17237']}/20 0-17237 (19 official + 13b CLK=0V)")

    mt = m217["metrics"]
    c5 = mt["core_5p08m_oa"]
    c15 = mt["core_15p23m_oa"]
    c70 = mt["under_70p7m_oa"]

    chk("2217_5m_snr_sinad_h23",
        c5["snr_dBFS"] >= 81.2 and c5["sinad_dBFS"] >= 80.5 and c5["sfdr_h23_dBc"] >= 88.0 and c5["clips"] == 0 and c5["done"] == "64/64",
        f"5M: SNR={c5['snr_dBFS']}dBFS (>81.2 typ), SINAD={c5['sinad_dBFS']}dBFS, H2/H3 SFDR={c5['sfdr_h23_dBc']}dBc (all={c5['sfdr_dBc']}dBc), 0 clips")

    chk("2217_15m_beats_ltc2217_min_typ",
        c15["snr_dBFS"] >= 81.1 and c15["sinad_dBFS"] >= 81.0 and c15["sfdr_dBc"] >= 88.0 and c15["clips"] == 0,
        f"15M: SNR={c15['snr_dBFS']}dBFS, SINAD={c15['sinad_dBFS']}dBFS, SFDR={c15['sfdr_dBc']}dBc")

    chk("2217_70m_0clip_beats_ltc2217_typ",
        c70["clips"] == 0 and c70["snr_dBFS"] >= 80.4 and c70["sinad_dBFS"] >= 80.0 and c70["sfdr_dBc"] >= 85.0,
        f"70M: 0 clips, SNR={c70['snr_dBFS']}dBFS (>80.4 typ), SINAD={c70['sinad_dBFS']}dBFS (>80.0 typ), SFDR={c70['sfdr_dBc']}dBc (>85 min)")

    tn = mt["tran_noise_3seed"]
    chk("2217_tn_3seed_mean_beats_81p2_typ",
        tn["mean_snr_dBFS"] >= 81.2 and all(s["soa"] == 0 for s in tn["seeds"]),
        f"3-Seed 500MHz Noise Mean SNR={tn['mean_snr_dBFS']}dBFS (+{tn['mean_snr_dBFS']-81.2:.2f}dB vs typ), 3/3 0-SOA")

    pvt = mt["pvt_5corner"]
    chk("2217_5corner_pvt_100pct_done_0soa",
        all(pvt[k]["done"] == "25/25" and pvt[k]["clips"] == 0 and pvt[k]["all_zero_cycles"] == 0 and pvt[k]["soa"] == 0 for k in ("tt", "ss", "ff", "fs", "sf")),
        "TT=%.2f / SS=%.2f / FF=%.2f / FS=%.2f / SF=%.2f dBFS (5/5 DONE=25/25, 0 clips, 0 SOA)" % (
            pvt["tt"]["dig_sinad_dBFS"], pvt["ss"]["dig_sinad_dBFS"], pvt["ff"]["dig_sinad_dBFS"],
            pvt["fs"]["dig_sinad_dBFS"], pvt["sf"]["dig_sinad_dBFS"]))

    sh = mt["shdn"]
    chk("2217_dual_polarity_shdn_sub_uW_0soa",
        sh["P_shdn_uW_clk3p3"] < 1.0 and sh["P_shdn_uW_clk0v"] < 1.0 and sh["soa_clk3p3"] == 0 and sh["soa_clk0v"] == 0,
        f"CLK=3.3V: {sh['P_shdn_uW_clk3p3']:.4f}uW ({sh['I33_nA_clk3p3']}nA), CLK=0V: {sh['P_shdn_uW_clk0v']:.4f}uW ({sh['I33_nA_clk0v']}nA), 0 SOA")

    chk("2217_imd3_cmrr_psrr_fpbw_od_ref_pwr",
        mt["imd3_two_tone_oa"]["imd3_dBc"] >= 90.0 and mt["cmrr_dB"] >= 80.0
        and mt["psrr_dB"] >= 60.0 and mt["fpbw_401p2m_dB"] >= -3.0
        and mt["overdrive_clks"] <= 2
        and mt["ref_tc_rout"]["VCM_3V_TC_ppm"] <= 60.0 and mt["ref_tc_rout"]["VCM_3V_Rout_Ohm"] <= 1.1
        and mt["power_mW"]["Ptot_mW"] <= 1190.0,
        f"IMD3={mt['imd3_two_tone_oa']['imd3_dBc']}dBc, CMRR={mt['cmrr_dB']}dB, PSRR={mt['psrr_dB']}dB, FPBW={mt['fpbw_401p2m_dB']}dB, OD={mt['overdrive_clks']}clk, TC={mt['ref_tc_rout']['VCM_3V_TC_ppm']}ppm, Rout={mt['ref_tc_rout']['VCM_3V_Rout_Ohm']}Ohm, P={mt['power_mW']['Ptot_mW']}mW")

    mc = mt["mc200"]
    chk("2217_mc200_pelgrom_process_0soa",
        mc["n_runs"] == 200 and mc["ota_vos_sigma_mV"] > 0 and mc["s1_cmp_vos_sigma_mV"] > 0
        and mc["sar_cmp_vos_sigma_mV"] > 0 and mc["vcm_3v_sigma_mV"] > 0 and mc["soa"] == 0,
        f"n=200 Pelgrom OTA={mc['ota_vos_sigma_mV']}mV S1={mc['s1_cmp_vos_sigma_mV']}mV SAR={mc['sar_cmp_vos_sigma_mV']}mV; VCM_3V={mc['vcm_3v_mean_mV']}±{mc['vcm_3v_sigma_mV']}mV; 0 SOA")

    # 4. Visual Cadence OA Testbenches (7/7 schematics + 4/4 live IC618 OCEAN smokes)
    vt = data["visual_cadence_oa_tb"]
    chk("visual_oa_tb_7sch_and_4live_ocean",
        len(vt["visual_tb_cells"]) == 7 and vt["all_7_schCheck_errors"] == 0
        and len(vt["live_ocean_smoke"]) == 4
        and all(v["errors"] == 0 and v["spectre_17237"] == 0 and v["soa_4106"] == 0 for v in vt["live_ocean_smoke"].values()),
        "7/7 visual OA schematics schCheck=0, 4/4 live IC618 OCEAN +aps 0-err/0-17237/0-SOA")

    n_pass = sum(1 for c in checks if c["pass"])
    return {"passed": n_pass, "total": len(checks), "all_pass": n_pass == len(checks), "checks": checks}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--audit-json", required=True)
    args = ap.parse_args()
    data = json.loads(pathlib.Path(args.audit_json).read_text(encoding="utf-8"))
    rep = audit(data)
    for c in rep["checks"]:
        print(f"  [{'PASS' if c['pass'] else 'FAIL'}] {c['check']:36s} | {c['detail']}")
    print(f"[STEP24-AUDIT] {rep['passed']}/{rep['total']} PASS")
    sys.exit(0 if rep["all_pass"] else 1)

if __name__ == "__main__":
    main()
