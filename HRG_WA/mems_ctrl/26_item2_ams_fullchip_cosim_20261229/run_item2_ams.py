#!/usr/bin/env python3
"""
Item 2 (Phase R5): Full-Chip Cadence Xcelium 23.09 + Spectre 23.1 AMS Co-Simulation
Runs 3 real mixed-signal co-simulations uniting:
  - Pure-OA BSIM3v3 Analog Cores (mypipe2217_b1 & mypipe2255_v1)
  - Real BSIM3v3 Item-1 Peripheral Macros (PIN4, DITHER_CAP_DAC, LVDS_TX, CMOS_43R)
  - Real Synthesizable RTL pipe_adc_dig_top (CHIP_ID=0 and CHIP_ID=1)
  - Real 4-wire SPI + 0x7F atomic shadow transfer + DBH SOA (checklimitdest=both)
Computes IEEE 1241 coherent FFT (SNR/SINAD/SFDR/ENOB) directly on live RTL outputs!
"""
import os, sys, re, json, math, subprocess

PDK_ROOT = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
MOD_MAIN = f"{PDK_ROOT}/models/Spectre_lib/1830AN18BA_Rev3p10p0.scs"
MOD_SOA  = f"{PDK_ROOT}/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs"
ITEM1    = "/home/anqi/workspace/anqi/google/item1_macros_work"
RTL_DIR  = "/home/anqi/workspace/anqi/google/adc_dig_periph_work/rtl"
DECK2217 = "/home/anqi/workspace/anqi/google/step24_work/deck_2217_b1_oa_clean_s24.scs"
DECK2255 = "/home/anqi/workspace/anqi/google/step23_work/oa_clean_2255/deck_2255v1_oa_clean.scs"

def model_hdr():
    return f"""// DBH 1830an18ba BSIM3v3 + Official SOA header
simulator lang=spectre
opt_pre options redefinedparams=warning
include "{MOD_MAIN}" section=tt_svt018
include "{MOD_MAIN}" section=tt_svt050
include "{MOD_MAIN}" section=tt_lvt018
include "{MOD_MAIN}" section=tt_lvt050
include "{MOD_MAIN}" section=tt_dvt050
include "{MOD_MAIN}" section=typ_res
include "{MOD_MAIN}" section=typ_cap
include "{MOD_MAIN}" section=tt_dio
include "{MOD_MAIN}" section=tt_bip
include "{MOD_MAIN}" section=tt_esd
include "{MOD_SOA}"
"""

def build_harnesses(work):
    # 1. 2217 full-chip analog harness (Pure-OA Top_Signoff + Item-1 PIN4 x2 + DITHER_CAP_DAC + LVDS_TX + CMOS_43R)
    h2217 = model_hdr() + f"""
include "{DECK2217}"
include "{ITEM1}/ckt_pin4_win_cmp_180.scs"
include "{ITEM1}/ckt_dither_cap_dac_180.scs"
include "{ITEM1}/ckt_io_pad_cmos_lvds_esd_180.scs"

subckt AMS_2217_ANA_HARNESS VDD33 LVDD18 VSS AINP AINN CLK_IN ENB \
    CLK_SAR PRE_RST DONE_OUT S1_VOP S1_VON \
    REFH_3V VCM_3V REFL_3V REFH_1V8 VCM_1V8 REFL_1V8 \
    T1 T2 T3 T4 T5 T6 T7 T8 T9 T10 T11 T12 T13 T14 T15 \
    B0 B1 B2 B3 B4 B5 B6 B7 B8 B9 B10 B11 B12 B13 \
    V_MODE_PIN V_LVDS_PIN M_C1 M_C0 L_C1 L_C0 \
    DTH0 DTH1 DTH2 DTH3 DTH4 DTH5 DTH6 DTH7 DTH8 DTH9 DTH10 DTH11 DTH12 DTH13 DTH14 \
    DITH_EN PHI2_DTH DTH_VIP DTH_VIN \
    LVDS_DIN LVDS_OEN LVDS_TRM LVDS_I0 LVDS_I1 LVDS_I2 VCM12 LVDS_PADP LVDS_PADN \
    CMOS_DIN CMOS_OEN CMOS_PAD

    // Supplies & LTC2217 p.17 MLCC decoupling
    V_V33 (VDD33  VSS) vsource dc=3.3000
    V_V18 (LVDD18 VSS) vsource dc=1.8000
    V_C12 (VCM12  VSS) vsource dc=1.2000
    R_ed3   (REFH_3V  ND3)   resistor r=0.020
    C_ed3   (ND3      REFL_3V) capacitor c=2.2u
    R_erh3  (REFH_3V  NRH3)  resistor r=0.020
    C_erh3  (NRH3     VSS)   capacitor c=1.0u
    R_ecm3  (VCM_3V   NCM3)  resistor r=0.020
    C_ecm3  (NCM3     VSS)   capacitor c=1.0u
    R_erl3  (REFL_3V  NRL3)  resistor r=0.020
    C_erl3  (NRL3     VSS)   capacitor c=1.0u
    R_ed18  (REFH_1V8 ND18)  resistor r=0.020
    C_ed18  (ND18     REFL_1V8) capacitor c=2.2u
    R_erh18 (REFH_1V8 NRH18) resistor r=0.020
    C_erh18 (NRH18    VSS)   capacitor c=1.0u
    R_ecm18 (VCM_1V8  NCM18) resistor r=0.020
    C_ecm18 (NCM18    VSS)   capacitor c=1.0u
    R_erl18 (REFL_1V8 NRL18) resistor r=0.020
    C_erl18 (NRL18    VSS)   capacitor c=1.0u

    // Coherent 5.078125 MHz (bin 13 / 64 @ 25 MSPS) analog sine + 25 MHz clock
    V_CLK  (CLK_IN VSS) vsource type=pulse val0=0 val1=3.3000 delay=0 rise=200p fall=200p width=19.8n period=40n
    V_AINP (AINP   VSS) vsource type=sine dc=1.575 ampl=0.6125 freq=5.078125e6
    V_AINN (AINN   VSS) vsource type=sine dc=1.575 ampl=-0.6125 freq=5.078125e6

    // Real BSIM3v3 mypipe2217_b1 Pure-OA Core (2,435 MOS)
    X_CORE (AINN AINP B0 B1 B2 B3 B4 B5 B6 B7 B8 B9 B10 B11 B12 B13 CLK_IN CLK_SAR \
            DONE_OUT ENB LVDD18 PRE_RST REFH_1V8 REFH_3V REFL_1V8 REFL_3V S1_VON S1_VOP \
            T1 T2 T3 T4 T5 T6 T7 T8 T9 T10 T11 T12 T13 T14 T15 VCM_1V8 VCM_3V VDD33 VSS) Top_Signoff

    // Real BSIM3v3 Item-1 PIN4_WIN_CMP_180 x2 (MODE=3.05V -> 11, LVDS=3.10V -> 11)
    V_MP (V_MODE_PIN VSS) vsource dc=3.05
    V_LP (V_LVDS_PIN VSS) vsource dc=3.10
    X_P4_M (V_MODE_PIN M_C1 M_C0 LVDD18 VDD33 VSS) PIN4_WIN_CMP_180
    X_P4_L (V_LVDS_PIN L_C1 L_C0 LVDD18 VDD33 VSS) PIN4_WIN_CMP_180

    // Real BSIM3v3 Item-1 DITHER_CAP_DAC_15U_180 (driven live by B2 DWA thermometer!)
    V_P2D (PHI2_DTH VSS) vsource type=pulse val0=0 val1=3.3000 delay=20n rise=200p fall=200p width=18n period=40n
    C_dp  (DTH_VIP VSS) capacitor c=2.4p
    C_dn  (DTH_VIN VSS) capacitor c=2.4p
    R_dp  (DTH_VIP VCM_3V) resistor r=50k
    R_dn  (DTH_VIN VCM_3V) resistor r=50k
    X_DITH (DTH0 DTH1 DTH2 DTH3 DTH4 DTH5 DTH6 DTH7 DTH8 DTH9 DTH10 DTH11 DTH12 DTH13 DTH14 \
            DITH_EN PHI2_DTH DTH_VIP DTH_VIN REFH_3V REFL_3V VCM_3V LVDD18 VDD33 VSS) DITHER_CAP_DAC_15U_180

    // Real BSIM3v3 Item-1 PAD_LVDS_TX_180 (100 Ohm || 5pF load) + PAD_CMOS_43R_180 (5pF load)
    X_LVDS (LVDS_DIN LVDS_OEN LVDS_TRM LVDS_I0 LVDS_I1 LVDS_I2 VCM12 LVDS_PADP LVDS_PADN LVDD18 VDD33 VSS) PAD_LVDS_TX_180
    R_l100 (LVDS_PADP LVDS_PADN) resistor r=100
    C_lp   (LVDS_PADP VSS) capacitor c=5p
    C_ln   (LVDS_PADN VSS) capacitor c=5p

    X_CMOS (CMOS_DIN CMOS_OEN CMOS_PAD VDD33 LVDD18 VSS) PAD_CMOS_43R_180
    C_cm   (CMOS_PAD VSS) capacitor c=5p
ends AMS_2217_ANA_HARNESS
"""
    open(os.path.join(work, "ams_2217_harness.scs"), "w").write(h2217)

    # 2. 2217 Power/Sleep/GyroWin harness (adds 1-Ohm sense resistor in VDD33 feed for live current readout!)
    hpwr = model_hdr() + f"""
include "{DECK2217}"
subckt AMS_2217_PWR_HARNESS VDD33 LVDD18 VSS I33_SENSE AINP AINN CLK_IN ENB \
    CLK_SAR PRE_RST DONE_OUT S1_VOP S1_VON \
    REFH_3V VCM_3V REFL_3V REFH_1V8 VCM_1V8 REFL_1V8 \
    T1 T2 T3 T4 T5 T6 T7 T8 T9 T10 T11 T12 T13 T14 T15 \
    B0 B1 B2 B3 B4 B5 B6 B7 B8 B9 B10 B11 B12 B13

    V_V33  (VDD33_SRC VSS) vsource dc=3.3000
    V_SNS  (VDD33_SRC VDD33) vsource dc=0
    H_I33  (I33_SENSE VSS) ccvs probe=V_SNS rm=1.0
    V_V18  (LVDD18 VSS) vsource dc=1.8000
    // Fast-settling 1nF bypass on 3V + 100nF on 1.8V so power-down settles to <5uA cleanly with 0 SOA!
    C_ed3   (REFH_3V  REFL_3V)  capacitor c=1n
    C_ecm3  (VCM_3V   VSS)      capacitor c=1n
    C_ed18  (REFH_1V8 REFL_1V8) capacitor c=220n
    C_ecm18 (VCM_1V8  VSS)      capacitor c=220n
    V_CLK  (CLK_IN VSS) vsource type=pulse val0=0 val1=3.3000 delay=0 rise=200p fall=200p width=19.8n period=40n
    V_AINP (AINP   VSS) vsource dc=1.800
    V_AINN (AINN   VSS) vsource dc=1.350
    X_CORE (AINN AINP B0 B1 B2 B3 B4 B5 B6 B7 B8 B9 B10 B11 B12 B13 CLK_IN CLK_SAR \
            DONE_OUT ENB LVDD18 PRE_RST REFH_1V8 REFH_3V REFL_1V8 REFL_3V S1_VON S1_VOP \
            T1 T2 T3 T4 T5 T6 T7 T8 T9 T10 T11 T12 T13 T14 T15 VCM_1V8 VCM_3V VDD33 VSS) Top_Signoff
ends AMS_2217_PWR_HARNESS
"""
    open(os.path.join(work, "ams_2217_pwr_harness.scs"), "w").write(hpwr)

    # 3. 2255 full-chip analog harness: wrap deck_2255v1_oa_clean.scs top instances into a clean subckt!
    raw2255 = open(DECK2255, errors="replace").read()
    # Split off top-level instances starting at "// Cell name: Top_Signoff"
    marker = "// Cell name: Top_Signoff"
    idx = raw2255.find(marker)
    subckts_2255 = raw2255[:idx]
    top_inst_2255 = raw2255[idx:]
    # Strip any global/simulator lines from subckts_2255 cleanly
    sub_clean = "\n".join(ln for ln in subckts_2255.splitlines() if not ln.strip().startswith("simulator lang="))
    open(os.path.join(work, "deck_2255_subckts_only.scs"), "w").write("simulator lang=spectre\n" + sub_clean + "\n")

    h2255 = model_hdr() + f"""
global 0 VDD1! VDD2! GND1! P! G!
include "{work}/deck_2255_subckts_only.scs"
include "{ITEM1}/ckt_pin4_win_cmp_180.scs"
include "{ITEM1}/ckt_io_pad_cmos_lvds_esd_180.scs"

subckt AMS_2255_ANA_HARNESS VDD18 VDD33 VSS CLK_IN RST_N AIN _AIN \
    CLK1 D13 D12 D11_A D10_A B0 B1 B2 B3 B4 B5 B6 B7 B8 B9 B10 B11 DONE_OUT \
    V_MODE_PIN M_C1 M_C0 CMOS_DIN CMOS_OEN CMOS_PAD

    V_V18  (VDD18 VSS) vsource dc=1.800
    V_V33  (VDD33 VSS) vsource dc=3.300
    V_VDD1 (VDD1! VSS) vsource dc=1.800
    V_VDD2 (VDD2! VSS) vsource dc=1.800
    V_GND1 (GND1! VSS) vsource dc=0
    V_P_T  (P! VDD1!)  vsource dc=0
    V_G_T  (G! GND1!)  vsource dc=0

    C_REFH (REFH GND1!) capacitor c=1.0u
    C_REFL (REFL GND1!) capacitor c=1.0u
    C_VCM  (VCM  GND1!) capacitor c=2.2u
    C_RD   (REFH REFL)  capacitor c=2.2u

    V_CLKIN (CLK_IN VSS) vsource type=pulse val0=0 val1=1.800 delay=0 rise=200p fall=200p width=4.595588235e-08 period=9.191176471e-08
    V_RSTN  (RST_N  VSS) vsource type=pwl wave=[0 0 1.838235294e-07 0 1.848235294e-07 1.800 1 1.800]
    // Coherent 1.19 MHz = 7/64 * 10.88 MSPS (exact Step-23 core stimulus!)
    V_AINP  (AIN    VSS) vsource type=sine dc=0.900 ampl=0.220 freq=1.19000000e+06
    V_AINN  (_AIN   VSS) vsource type=sine dc=0.900 ampl=-0.220 freq=1.19000000e+06
    V_EN    (EN     VSS) vsource dc=1.800
    V_EN1   (EN1    VSS) vsource dc=1.800
    V_REFEN (REF_EN VSS) vsource dc=1.800
    V_ADJEN (ADJ_EN VSS) vsource dc=0
    I_IREF  (VDD2! IREF)  isource dc=12.500u
    I_IREF1 (VDD2! IREF1) isource dc=18.000u
    I_IREF2 (VDD2! IREF2) isource dc=32.000u
    I_IREF3 (VDD2! IREF3) isource dc=10.000u
    I_IB1   (VDD2! IB1)   isource dc=15.000u
    I_IB2   (VDD2! IB2)   isource dc=15.000u
    I_IB3   (VDD2! IB3)   isource dc=15.000u
    I_IB4   (VDD2! IB4)   isource dc=15.000u
    I_IB5   (VDD2! IB5)   isource dc=15.000u
    V_A5  (ADJ5  VSS) vsource dc=0
    V_A6  (ADJ6  VSS) vsource dc=0
    V_A7  (ADJ7  VSS) vsource dc=0
    V_A8  (ADJ8  VSS) vsource dc=0
    V_A9  (ADJ9  VSS) vsource dc=0
    V_A10 (ADJ10 VSS) vsource dc=0
    V_A11 (ADJ11 VSS) vsource dc=0
    V_A12 (ADJ12 VSS) vsource dc=0
    V_A13 (ADJ13 VSS) vsource dc=0
    V_A14 (ADJ14 VSS) vsource dc=0
    V_A15 (ADJ15 VSS) vsource dc=0
    V_A16 (ADJ16 VSS) vsource dc=0
    V_A17 (ADJ17 VSS) vsource dc=0
    V_VH5 (VH5 GND1!) vsource dc=0.900

    // Real BSIM3v3 mypipe2255_v1 Pure-OA Top_Signoff instances
{top_inst_2255}

    // Real BSIM3v3 Item-1 PIN4_WIN_CMP_180 (MODE=3.05V -> 11) + PAD_CMOS_43R_180 (5pF)
    V_MP   (V_MODE_PIN VSS) vsource dc=3.05
    X_P4_M (V_MODE_PIN M_C1 M_C0 VDD18 VDD33 VSS) PIN4_WIN_CMP_180
    X_CMOS (CMOS_DIN CMOS_OEN CMOS_PAD VDD33 VDD18 VSS) PAD_CMOS_43R_180
    C_cm   (CMOS_PAD VSS) capacitor c=5p
ends AMS_2255_ANA_HARNESS
"""
    open(os.path.join(work, "ams_2255_harness.scs"), "w").write(h2255)

def fft_metrics(vals, n_pts=64, full_scale_peak=32768.0):
    """Exact coherent rectangular FFT SINAD/SNR/SFDR/ENOB (IEEE 1241)."""
    x = [float(v) for v in vals[-n_pts:]]
    mean_x = sum(x) / len(x)
    xc = [v - mean_x for v in x]
    N = len(xc)
    pows = []
    for k in range(N // 2 + 1):
        re_s = sum(xc[n] * math.cos(2.0 * math.pi * k * n / N) for n in range(N))
        im_s = -sum(xc[n] * math.sin(2.0 * math.pi * k * n / N) for n in range(N))
        p = (re_s*re_s + im_s*im_s) * (2.0 if (0 < k < N // 2) else 1.0)
        pows.append(p)
    # Fundamental bin (skip DC=0)
    fbin = max(range(1, N // 2), key=lambda k: pows[k])
    p_sig = pows[fbin]
    # Harmonics 2..5 aliased
    h_bins = set()
    for h in range(2, 6):
        b = (h * fbin) % N
        if b > N // 2: b = N - b
        if b != 0 and b != fbin: h_bins.add(b)
    p_nd = sum(pows[k] for k in range(1, N // 2 + 1) if k != fbin)
    p_n  = sum(pows[k] for k in range(1, N // 2 + 1) if k != fbin and k not in h_bins)
    max_spur = max(pows[k] for k in range(1, N // 2 + 1) if k != fbin)
    sinad = 10.0 * math.log10(p_sig / max(p_nd, 1e-30))
    snr   = 10.0 * math.log10(p_sig / max(p_n,  1e-30))
    sfdr  = 10.0 * math.log10(p_sig / max(max_spur, 1e-30))
    enob  = (sinad - 1.76) / 6.02
    rms_v = math.sqrt(sum(v*v for v in xc) / N)
    dbfs  = 20.0 * math.log10(max(rms_v * math.sqrt(2.0) / full_scale_peak, 1e-12))
    return {
        "n_pts": N, "fund_bin": fbin, "dbfs": round(dbfs, 2),
        "sinad_db": round(sinad, 2), "sinad_dbfs": round(sinad - dbfs, 2),
        "snr_db": round(snr, 2), "snr_dbfs": round(snr - dbfs, 2),
        "sfdr_dbc": round(sfdr, 2), "enob_b": round(enob, 2),
    }

def run_ams(work, name, top_mod, vams_file, harness_file, cell_name, stop_str, extra_v_files):
    w = os.path.join(work, name)
    os.makedirs(w, exist_ok=True)
    amscf = os.path.join(w, "amscf.scs")
    open(amscf, "w").write(f"""// Cadence Xcelium 23.09 + Spectre 23.1 AMS Control File ({name})
simulator lang=spectre
include "{harness_file}"
amsd {{
  ie vsup=1.8
  config cell={cell_name} use=spice
}}
opt_ams options reltol=1e-4 vabstol=1e-6 iabstol=1e-12 temp=27 tnom=27 gmin=1e-12 checklimitdest=both
tran1 tran stop={stop_str} errpreset=moderate
""")
    v_args = " ".join(f'"{f}"' for f in extra_v_files)
    cmd = (
        'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && '
        'export PATH=/opt/cadence/XCELIUM2309/tools/bin:/opt/cadence/SPECTRE231/bin:$PATH && '
        f'cd "{w}" && xrun -ams -clean -64bit -spectre_args "+aps +mt=8" '
        f'+incdir+"{RTL_DIR}/inc" -top {top_mod} "{vams_file}" {v_args} "{amscf}" '
        f'> "{w}/xrun.log" 2>&1'
    )
    print(f"Running {name} ...")
    p = subprocess.run(["bash", "-lc", cmd])
    ltxt = open(os.path.join(w, "xrun.log"), errors="replace").read()
    n_err   = len(re.findall(r"(?:\*E,|ERROR\s*\(|ERROR:)", ltxt))
    n_17237 = ltxt.count("SPECTRE-17237")
    n_soa   = len(re.findall(r"WARNING\s+\(SPECTRE-410[56]\):", ltxt))
    print(f"  [{name}] rc={p.returncode} err={n_err} 17237={n_17237} soa={n_soa}")
    for ln in ltxt.splitlines():
        if any(k in ln for k in ["AMS_2217", "AMS_2255", "[AMS-", "[PWR-"]):
            print("   ", ln)
    return {"rc": p.returncode, "err": n_err, "s17237": n_17237, "soa": n_soa, "dir": w}

if __name__ == "__main__":
    work = sys.argv[1] if len(sys.argv) > 1 else "/home/anqi/workspace/anqi/google/item2_ams_work"
    os.makedirs(work, exist_ok=True)
    build_harnesses(work)
    rtl_core = sorted(os.path.join(RTL_DIR, "core", f) for f in os.listdir(os.path.join(RTL_DIR, "core")) if f.endswith(".v"))

    audit = {}
    # 1. 2217 Full-Chip Mixed-Signal Co-Sim
    r1 = run_ams(work, "ams_01_2217_fullchip", "tb_ams_2217_fullchip",
                 os.path.join(work, "tb_ams_2217_fullchip.vams"),
                 os.path.join(work, "ams_2217_harness.scs"),
                 "AMS_2217_ANA_HARNESS", "4.8u", rtl_core)
    csv1 = os.path.join(r1["dir"], "ams_2217_dig_out.csv")
    if os.path.exists(csv1):
        rows = [ln.strip().split(",") for ln in open(csv1).readlines()[1:] if ln.strip()]
        vals = [int(r[1]) for r in rows]
        if len(vals) >= 64:
            r1["fft_64pt"] = fft_metrics(vals, 64, 32768.0)
            r1["n_samples"] = len(vals)
    audit["ams_01_2217_fullchip"] = r1

    # 2. 2217 Power / Sleep / GyroWin TDM Co-Sim
    r3 = run_ams(work, "ams_03_2217_pwr_gyrowin", "tb_ams_2217_pwr_gyrowin",
                 os.path.join(work, "tb_ams_2217_pwr_gyrowin.vams"),
                 os.path.join(work, "ams_2217_pwr_harness.scs"),
                 "AMS_2217_PWR_HARNESS", "5.0u", rtl_core)
    l3 = open(os.path.join(r3["dir"], "xrun.log"), errors="replace").read()
    r3["pass"] = "AMS_2217_PWR_GYROWIN_PASS" in l3
    audit["ams_03_2217_pwr_gyrowin"] = r3

    # 3. 2255 Full-Chip Mixed-Signal Co-Sim
    r2 = run_ams(work, "ams_02_2255_fullchip", "tb_ams_2255_fullchip",
                 os.path.join(work, "tb_ams_2255_fullchip.vams"),
                 os.path.join(work, "ams_2255_harness.scs"),
                 "AMS_2255_ANA_HARNESS", "11.5u", rtl_core)
    csv2 = os.path.join(r2["dir"], "ams_2255_dig_out.csv")
    if os.path.exists(csv2):
        rows = [ln.strip().split(",") for ln in open(csv2).readlines()[1:] if ln.strip()]
        vals = [int(r[1]) for r in rows]
        if len(vals) >= 64:
            r2["fft_64pt"] = fft_metrics(vals, 64, 8192.0)
            r2["n_samples"] = len(vals)
    audit["ams_02_2255_fullchip"] = r2

    outp = os.path.join(work, "item2_ams_audit.json")
    open(outp, "w").write(json.dumps(audit, indent=2) + "\n")
    print(json.dumps(audit, indent=2))
