#!/usr/bin/env python3
"""
Item 1: Generate, run (Spectre +aps, checklimitdest=both, 5 PVT corners),
and audit all 4 DBH 1830an18ba analog/mixed-signal peripheral macros:
  1. DITHER_CAP_DAC_15U_180
  2. DCS_ANALOG_STAB_180 (+ pss/pnoise jitter)
  3. PIN4_WIN_CMP_180
  4. IO_PAD_CMOS_LVDS_ESD_180 (PAD_CMOS_43R, PAD_LVDS_TX, PAD_CLK_DIFF_RX)
"""
import os, sys, re, json, math, subprocess, concurrent.futures

PDK_ROOT = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
MOD_MAIN = f"{PDK_ROOT}/models/Spectre_lib/1830AN18BA_Rev3p10p0.scs"
MOD_SOA  = f"{PDK_ROOT}/models/Spectre_lib/1830AN18BA_Rev3p10p0_SOA.scs"

CORNERS = {
    "tt": ("tt", 27,  1.80, 3.30),
    "ss": ("ss", 85,  1.62, 2.97),
    "ff": ("ff", -40, 1.95, 3.63),
    "fs": ("fs", 27,  1.80, 3.30),
    "sf": ("sf", 27,  1.80, 3.30),
}

def hdr(corner="tt", temp=27):
    sec = corner
    rsec = "high_res" if corner == "ss" else ("low_res" if corner == "ff" else "typ_res")
    csec = "typ_cap"
    dsec = "ss_dio" if corner == "ss" else ("ff_dio" if corner == "ff" else "tt_dio")
    return f"""// Auto-generated Item-1 Macro Signoff Bench ({corner}, T={temp}C)
simulator lang=spectre
global 0
opt_pre options redefinedparams=warning
include "{MOD_MAIN}" section={sec}_svt018
include "{MOD_MAIN}" section={sec}_svt050
include "{MOD_MAIN}" section={rsec}
include "{MOD_MAIN}" section={csec}
include "{MOD_MAIN}" section={dsec}
include "{MOD_MAIN}" section={sec}_esd
include "{MOD_SOA}"
opt_s options temp={temp} tnom=25 reltol=1e-4 vabstol=1e-6 iabstol=1e-12 checklimitdest=both
"""

def gen_benches(work):
    bdir = os.path.join(work, "benches")
    os.makedirs(bdir, exist_ok=True)
    benches = []

    # 1. DITHER_CAP_DAC_15U_180 (TT 16-code linearity + DITH_EN=0 isolation + 5 PVT)
    for cname, (sec, temp, v18, v33) in CORNERS.items():
        vrefh = v33 * (2.30 / 3.30)
        vrefl = v33 * (1.00 / 3.30)
        vcm   = v33 * 0.50
        # Sweep k = 0, 5, 10, 15 in PVT, and full 0..15 + EN=0 in TT
        # Use 16 cycles of 10ns each (160ns) for TT, 4 cycles (40ns) for corners
        n_cyc = 17 if cname == "tt" else 5
        t_stop = n_cyc * 10.0
        # Build PWL waveforms for DTH0..DTH14 (cycle c has k=c for c=0..15, then EN=0 at c=16)
        pwl_lines = []
        for idx in range(15):
            pts = ["0 0"]
            if cname == "tt":
                for c in range(17):
                    t0 = c * 10.0 + 0.2
                    t1 = c * 10.0 + 0.5
                    t2 = (c + 1) * 10.0 - 0.1
                    val = v18 if (c < 16 and idx < c) else (v18 if c == 16 and idx < 15 else 0.0)
                    pts.append(f"{t0:.2f}n {val if c==0 else (v18 if (c-1<16 and idx<c-1) else 0.0):.3f}")
                    pts.append(f"{t1:.2f}n {val:.3f}")
                    pts.append(f"{t2:.2f}n {val:.3f}")
            else:
                ks = [0, 5, 10, 15, 15]
                for c, k in enumerate(ks):
                    t0 = c * 10.0 + 0.2
                    t1 = c * 10.0 + 0.5
                    t2 = (c + 1) * 10.0 - 0.1
                    prev_v = v18 if (c > 0 and idx < ks[c-1]) else 0.0
                    val = v18 if idx < k else 0.0
                    pts.append(f"{t0:.2f}n {prev_v:.3f} {t1:.2f}n {val:.3f} {t2:.2f}n {val:.3f}")
            pwl_lines.append(f"V_dth{idx} (dth{idx} 0) vsource type=pwl wave=[ {' '.join(pts)} ]")

        en_drop = (n_cyc - 1) * 10.0
        scs = hdr(sec, temp) + f"""
include "{work}/ckt_dither_cap_dac_180.scs"
V_v18  (vdd18 0) vsource dc={v18}
V_v33  (vdd33 0) vsource dc={v33}
V_rh   (refh  0) vsource dc={vrefh:.4f}
V_rl   (refl  0) vsource dc={vrefl:.4f}
V_cm   (vcm   0) vsource dc={vcm:.4f}
V_en   (dith_en 0) vsource type=pwl wave=[ 0 {v18} {en_drop-0.2:.2f}n {v18} {en_drop+0.1:.2f}n 0 {t_stop:.1f}n 0 ]
// PHI2 high on [4.5n..9.5n] of each 10ns period; RST_SUM resets VIP/VIN to VCM on [0..4.0n]
V_phi2 (phi2 0) vsource type=pulse val0=0 val1={v33} delay=4.5n rise=0.15n fall=0.15n width=4.8n period=10n
V_rst  (rst  0) vsource type=pulse val0=0 val1={v33} delay=0.5n rise=0.15n fall=0.15n width=3.2n period=10n
{chr(10).join(pwl_lines)}

// Realistic 2.4 pF Stage-1 MDAC summing node load + reset switch during PHI1
C_s1p (vip_sum 0) capacitor c=2.4p
C_s1n (vin_sum 0) capacitor c=2.4p
S_rp  (vip_sum vcm rst 0) relay vt1={v33*0.4:.2f} vt2={v33*0.6:.2f} rclosed=10 ropen=1e11
S_rn  (vin_sum vcm rst 0) relay vt1={v33*0.4:.2f} vt2={v33*0.6:.2f} rclosed=10 ropen=1e11

X_DUT (dth0 dth1 dth2 dth3 dth4 dth5 dth6 dth7 dth8 dth9 dth10 dth11 dth12 dth13 dth14 \
       dith_en phi2 vip_sum vin_sum refh refl vcm vdd18 vdd33 0) DITHER_CAP_DAC_15U_180

tran1 tran stop={t_stop:.1f}n maxstep=0.05n
save vip_sum vin_sum phi2 dith_en
"""
        tag = f"m1_dither_{cname}"
        fp = os.path.join(bdir, f"{tag}.scs")
        open(fp, "w").write(scs)
        benches.append(tag)

    # 2. DCS_ANALOG_STAB_180 (duty 30% & 70% @ 105MHz across 5 PVT + bypass + shdn + 125MHz TT)
    dcs_cases = [
        ("m2_dcs_d30_105m_tt", "tt", 9.5238, 0.30, 1, 0),
        ("m2_dcs_d70_105m_tt", "tt", 9.5238, 0.70, 1, 0),
        ("m2_dcs_d30_125m_tt", "tt", 8.0000, 0.30, 1, 0),
        ("m2_dcs_d70_125m_tt", "tt", 8.0000, 0.70, 1, 0),
        ("m2_dcs_byp_d30_tt",  "tt", 9.5238, 0.30, 0, 0),
        ("m2_dcs_shdn_tt",     "tt", 9.5238, 0.50, 1, 1),
        ("m2_dcs_d30_105m_ss", "ss", 9.5238, 0.30, 1, 0),
        ("m2_dcs_d70_105m_ff", "ff", 9.5238, 0.70, 1, 0),
        ("m2_dcs_d30_105m_fs", "fs", 9.5238, 0.30, 1, 0),
        ("m2_dcs_d70_105m_sf", "sf", 9.5238, 0.70, 1, 0),
    ]
    for tag, cname, per, duty, dcs_en, shdn in dcs_cases:
        sec, temp, v18, v33 = CORNERS[cname]
        tr = 0.12
        pw = per * duty - tr
        tstop = 100.0 if (dcs_en == 0 or shdn == 1) else 900.0
        scs = hdr(sec, temp) + f"""
include "{work}/ckt_dcs_analog_stab_180.scs"
V_v33  (vdd33 0) vsource dc={v33}
V_en   (dcs_en 0) vsource dc={v33 if dcs_en else 0}
V_shdn (shdn   0) vsource dc={v33 if shdn else 0}
V_clk  (clk_in 0) vsource type=pulse val0=0 val1={v33} delay=1n rise={tr}n fall={tr}n width={pw:.4f}n period={per:.4f}n

X_DCS (clk_in dcs_en shdn clk_out clk_outb vdd33 0) DCS_ANALOG_STAB_180
C_l1 (clk_out  0) capacitor c=150f
C_l2 (clk_outb 0) capacitor c=150f

dc1 dc
tran1 tran stop={tstop:.1f}n maxstep=0.05n
save clk_in clk_out clk_outb X_DCS.V_CTRL X_DCS.V_AVG X_DCS.V_AVGB V_v33:p
"""
        open(os.path.join(bdir, f"{tag}.scs"), "w").write(scs)
        benches.append(tag)

    # 2b. DCS + CLK_DIFF_RX PSS + PNOISE RMS Jitter bench (105 MHz TT)
    scs_jn = hdr("tt", 27) + f"""
include "{work}/ckt_dcs_analog_stab_180.scs"
include "{work}/ckt_io_pad_cmos_lvds_esd_180.scs"
V_v33  (vdd33 0) vsource dc=3.30
V_en   (dcs_en 0) vsource dc=3.30
V_shdn (shdn   0) vsource dc=0
// 400 mVpp differential 105 MHz sine clock centered at 1.65V
V_cp (encp 0) vsource type=sine dc=1.65 ampl=0.20 freq=105e6
V_cn (encn 0) vsource type=sine dc=1.65 ampl=-0.20 freq=105e6

X_RX  (encp encn shdn clk_rx vdd33 0) PAD_CLK_DIFF_RX_180
X_DCS (clk_rx dcs_en shdn clk_out clk_outb vdd33 0) DCS_ANALOG_STAB_180
C_l1  (clk_out  0) capacitor c=150f
C_l2  (clk_outb 0) capacitor c=150f

pss1 pss fund=105e6 harms=31 errpreset=moderate tstab=900n saveinit=no
pnoise1 (clk_out 0) pnoise start=10k stop=52.5e6 dec=15 maxsideband=30 noisetype=timeaverage
"""
    open(os.path.join(bdir, "m2_clk_dcs_jitter_tt.scs"), "w").write(scs_jn)
    benches.append("m2_clk_dcs_jitter_tt")

    # 3. PIN4_WIN_CMP_180 (full 0..VDD33 up+down ramp to measure exact 3 thresholds & hysteresis across 5 PVT)
    for cname, (sec, temp, v18, v33) in CORNERS.items():
        scs = hdr(sec, temp) + f"""
include "{work}/ckt_pin4_win_cmp_180.scs"
V_v18 (vdd18 0) vsource dc={v18}
V_v33 (vdd33 0) vsource dc={v33}
V_pin (v_pin 0) vsource type=pwl wave=[ 0 0 1u {v33} 2u 0 ]

X_P4 (v_pin code1 code0 vdd18 vdd33 0) PIN4_WIN_CMP_180
C_1 (code1 0) capacitor c=50f
C_0 (code0 0) capacitor c=50f

tran1 tran stop=2u maxstep=1n
save v_pin code1 code0 V_v33:p V_v18:p
"""
        tag = f"m3_pin4_{cname}"
        open(os.path.join(bdir, f"{tag}.scs"), "w").write(scs)
        benches.append(tag)

    # 4A. PAD_CMOS_43R_180 (125 MHz on 5pF load + R_out + OEN=0 Hi-Z across 5 PVT + OVDD=1.8V)
    for cname, (sec, temp, v18, v33) in CORNERS.items():
        scs = hdr(sec, temp) + f"""
include "{work}/ckt_io_pad_cmos_lvds_esd_180.scs"
V_v18  (vdd18 0) vsource dc={v18}
V_ovdd (ovdd  0) vsource dc={v33}
V_din  (din 0) vsource type=pulse val0=0 val1={v18} delay=2n rise=0.1n fall=0.1n width=3.9n period=8n
V_oen  (oen 0) vsource type=pwl wave=[ 0 {v18} 32n {v18} 32.2n 0 50n 0 ]

X_PAD   (din oen pad ovdd vdd18 0) PAD_CMOS_43R_180
X_CLAMP (ovdd 0) IO_ESD_RAIL_CLAMP
C_load  (pad 0) capacitor c=5p
// Weak 100k pull to midrail to prove OEN=0 Hi-Z leakage
R_hiz   (pad vmid_h) resistor r=100k
V_hiz   (vmid_h 0) vsource dc={v33*0.5:.3f}

// Static R_out probe instance (DIN=1, OEN=1, 5mA pull-down)
V_dhi (dhi 0) vsource dc={v18}
V_ohi (ohi 0) vsource dc={v18}
X_PRB (dhi ohi pad_r ovdd vdd18 0) PAD_CMOS_43R_180
I_prb (pad_r 0) isource dc=5m

dc1 dc
tran1 tran stop=50n maxstep=0.05n
save din oen pad pad_r V_ovdd:p X_PAD.R_dmp:1
"""
        tag = f"m4a_cmos_pad_{cname}"
        open(os.path.join(bdir, f"{tag}.scs"), "w").write(scs)
        benches.append(tag)

    # 4B. PAD_LVDS_TX_180 (Std 3.5mA & LP 1.75mA & TERMON & OEN=0 @ 125MHz/250Mbps across 5 PVT)
    for cname, (sec, temp, v18, v33) in CORNERS.items():
        scs = hdr(sec, temp) + f"""
include "{work}/ckt_io_pad_cmos_lvds_esd_180.scs"
V_v18  (vdd18 0) vsource dc={v18}
V_v33  (vdd33 0) vsource dc={v33}
V_cm12 (vcm12 0) vsource dc=1.20
// 125 MHz toggle = 250 Mbps DDR LVDS!
V_din  (din 0) vsource type=pulse val0=0 val1={v18} delay=10n rise=0.1n fall=0.1n width=3.9n period=8n
// [0..60n]: Std 3.5mA (ILV=110); [60..110n]: LP 1.75mA (ILV=010); [110..150n]: Std+TERMON=1; [150..180n]: OEN=0 Hi-Z
V_oen  (oen  0) vsource type=pwl wave=[ 0 {v18} 150n {v18} 150.2n 0 180n 0 ]
V_trm  (trm  0) vsource type=pwl wave=[ 0 0 110n 0 110.2n {v18} 150n {v18} 150.2n 0 180n 0 ]
V_ilv0 (ilv0 0) vsource dc=0
V_ilv1 (ilv1 0) vsource dc={v18}
V_ilv2 (ilv2 0) vsource type=pwl wave=[ 0 {v18} 60n {v18} 60.2n 0 110n 0 110.2n {v18} 180n {v18} ]

X_LVDS (din oen trm ilv0 ilv1 ilv2 vcm12 padp padn vdd18 vdd33 0) PAD_LVDS_TX_180
R_ext  (padp padn) resistor r=100
C_lp   (padp 0) capacitor c=5p
C_ln   (padn 0) capacitor c=5p

tran1 tran stop=180n maxstep=0.05n
save din oen trm padp padn V_v33:p
"""
        tag = f"m4b_lvds_pad_{cname}"
        open(os.path.join(bdir, f"{tag}.scs"), "w").write(scs)
        benches.append(tag)

    # 4C. PAD_CLK_DIFF_RX_180 (200mVpp diff @ 125MHz + SHDN across 5 PVT)
    for cname, (sec, temp, v18, v33) in CORNERS.items():
        cm = v33 * 0.50
        scs = hdr(sec, temp) + f"""
include "{work}/ckt_io_pad_cmos_lvds_esd_180.scs"
V_v33  (vdd33 0) vsource dc={v33}
V_shdn (shdn  0) vsource type=pwl wave=[ 0 0 40n 0 40.2n {v33} 60n {v33} ]
V_cp   (encp  0) vsource type=sine dc={cm:.3f} ampl=0.10 freq=125e6
V_cn   (encn  0) vsource type=sine dc={cm:.3f} ampl=-0.10 freq=125e6

X_RX (encp encn shdn clk_out vdd33 0) PAD_CLK_DIFF_RX_180
C_l  (clk_out 0) capacitor c=150f

tran1 tran stop=60n maxstep=0.04n
save encp encn clk_out shdn V_v33:p
"""
        tag = f"m4c_clk_rx_{cname}"
        open(os.path.join(bdir, f"{tag}.scs"), "w").write(scs)
        benches.append(tag)

    return benches

def run_one(args):
    work, tag = args
    bfile = os.path.join(work, "benches", f"{tag}.scs")
    ldir  = os.path.join(work, "logs")
    rdir  = f"/tmp/item1_{tag}"
    os.makedirs(ldir, exist_ok=True)
    logf  = os.path.join(ldir, f"{tag}.log")
    cmd = f'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && rm -rf "{rdir}" && spectre -64 +aps +mt=4 -format psfascii -raw "{rdir}" "=log" "{logf}" "{bfile}"'
    p = subprocess.run(["bash", "-lc", cmd], capture_output=True, text=True)
    return tag, p.returncode, logf, rdir

def parse_psf_ascii_tran(path):
    """Lightweight parser for psfascii tran file -> dict of lists."""
    txt = open(path, errors="replace").read()
    m = re.search(r"VALUE\s*\n(.*)\nEND", txt, re.S)
    if not m:
        return {}
    body = m.group(1)
    data = {}
    for ln in body.splitlines():
        ln = ln.strip()
        if not ln: continue
        parts = ln.split()
        if len(parts) >= 2 and parts[0].startswith('"'):
            k = parts[0].strip('"')
            try:
                v = float(parts[1])
                data.setdefault(k, []).append(v)
            except ValueError:
                pass
    return data

def audit_all(work, tags):
    res = {"benches": {}, "summary": {}}
    total_err = total_17237 = total_soa = 0

    for tag in tags:
        logf = os.path.join(work, "logs", f"{tag}.log")
        rdir = f"/tmp/item1_{tag}"
        ltxt = open(logf, errors="replace").read() if os.path.exists(logf) else ""
        n_err   = len(re.findall(r"ERROR[\s(:]", ltxt))
        n_17237 = ltxt.count("SPECTRE-17237")
        n_soa   = len(re.findall(r"WARNING\s+\(SPECTRE-410[56]\):", ltxt))
        total_err += n_err; total_17237 += n_17237; total_soa += n_soa

        info = {"err": n_err, "s17237": n_17237, "soa": n_soa, "metrics": {}}
        tran_f = os.path.join(rdir, "tran1.tran.tran")
        if not os.path.exists(tran_f):
            tran_f = os.path.join(rdir, "tran1.tran")
        if os.path.exists(tran_f):
            d = parse_psf_ascii_tran(tran_f)
            t = d.get("time", [])

            def at_time(sig, t_target):
                vals = d.get(sig, [])
                if not t or not vals: return None
                best = min(range(len(t)), key=lambda i: abs(t[i] - t_target))
                return vals[best]

            if tag.startswith("m1_dither_"):
                vip = d.get("vip_sum", []); vin = d.get("vin_sum", [])
                if tag.endswith("_tt") and vip:
                    steps = [at_time("vip_sum", (c*10.0 + 9.0)*1e-9) - at_time("vin_sum", (c*10.0 + 9.0)*1e-9) for c in range(16)]
                    en0_v = at_time("vip_sum", 169.0e-9) - at_time("vin_sum", 169.0e-9)
                    lsb = (steps[-1] - steps[0]) / 15.0
                    inls = [((steps[k] - steps[0]) / lsb - k) for k in range(16)] if abs(lsb) > 1e-6 else [999]
                    info["metrics"] = {
                        "v_code0_mV": round(steps[0]*1e3, 3),
                        "v_code15_mV": round(steps[-1]*1e3, 3),
                        "step_mV": round(lsb*1e3, 3),
                        "max_abs_inl_lsb": round(max(abs(x) for x in inls), 4),
                        "dith_en0_uV": round(abs(en0_v)*1e6, 3),
                    }
                elif vip:
                    v0 = at_time("vip_sum", 9.0e-9) - at_time("vin_sum", 9.0e-9)
                    v15 = at_time("vip_sum", 39.0e-9) - at_time("vin_sum", 39.0e-9)
                    en0 = at_time("vip_sum", 49.0e-9) - at_time("vin_sum", 49.0e-9)
                    info["metrics"] = {"v0_mV": round(v0*1e3, 2), "v15_mV": round(v15*1e3, 2), "en0_uV": round(abs(en0)*1e6, 2)}

            elif tag.startswith("m2_dcs_"):
                co = d.get("clk_out", [])
                iv = d.get("V_v33:p", [])
                if "shdn" in tag and iv:
                    i_shdn = abs(at_time("V_v33:p", 90e-9))
                    info["metrics"] = {"i_shdn_uA": round(i_shdn*1e6, 3)}
                elif co:
                    vth = 0.5 * (max(co) + min(co))
                    # Measure duty cycle over last 3 periods
                    t_end = t[-1]
                    t_win = t_end - 35e-9
                    hi_t = tot_t = 0.0
                    for i in range(1, len(t)):
                        if t[i] >= t_win:
                            dt = t[i] - t[i-1]
                            tot_t += dt
                            if 0.5*(co[i]+co[i-1]) > vth:
                                hi_t += dt
                    duty_pct = 100.0 * hi_t / tot_t if tot_t > 0 else 0.0
                    # Also measure per-cycle duty on final complete period
                    rises, falls = [], []
                    for i in range(1, len(t)):
                        if t[i] >= t_win:
                            if co[i-1] < vth <= co[i]:
                                f = (vth - co[i-1]) / (co[i] - co[i-1] + 1e-18)
                                rises.append(t[i-1] + f*(t[i]-t[i-1]))
                            elif co[i-1] > vth >= co[i]:
                                f = (co[i-1] - vth) / (co[i-1] - co[i] + 1e-18)
                                falls.append(t[i-1] + f*(t[i]-t[i-1]))
                    cyc_duty = duty_pct
                    if len(rises) >= 2:
                        r0, r1 = rises[-2], rises[-1]
                        f_in = [x for x in falls if r0 < x < r1]
                        if f_in:
                            cyc_duty = 100.0 * (f_in[0] - r0) / (r1 - r0)
                    info["metrics"] = {
                        "duty_out_pct": round(cyc_duty, 2),
                        "v_ctrl_V": round(at_time("X_DCS.V_CTRL", t_end - 1e-9) or 0, 3),
                        "swing_V": round(max(co[-200:]) - min(co[-200:]), 3),
                    }

            elif tag.startswith("m3_pin4_"):
                vp = d.get("v_pin", []); c1 = d.get("code1", []); c0 = d.get("code0", [])
                iv33 = d.get("V_v33:p", [])
                vdd33 = max(vp) if vp else 3.3
                vth_d = 0.5 * max(c1) if c1 else 0.9
                # Rising ramp [0..1us]
                up_codes = {}
                for i in range(len(t)):
                    if t[i] <= 1.0e-6:
                        code = (2 if c1[i] > vth_d else 0) + (1 if c0[i] > vth_d else 0)
                        if code not in up_codes:
                            up_codes[code] = vp[i]
                dn_codes = {}
                for i in range(len(t)):
                    if t[i] > 1.0e-6:
                        code = (2 if c1[i] > vth_d else 0) + (1 if c0[i] > vth_d else 0)
                        if code not in dn_codes:
                            dn_codes[code] = vp[i]
                # Check midpoint values at 0.08, 0.33, 0.67, 0.92 * vdd33 on rising ramp
                mids = []
                for frac in [0.08, 0.33, 0.67, 0.92]:
                    tt_m = frac * 1.0e-6
                    b1 = 1 if (at_time("code1", tt_m) or 0) > vth_d else 0
                    b0 = 1 if (at_time("code0", tt_m) or 0) > vth_d else 0
                    mids.append(2*b1 + b0)
                info["metrics"] = {
                    "codes_at_4levels": mids,
                    "th_up_frac": {str(k): round(v/vdd33, 4) for k, v in sorted(up_codes.items()) if k > 0},
                    "i_vdd33_uA": round(abs(sum(iv33)/len(iv33))*1e6, 2) if iv33 else 0,
                }

            elif tag.startswith("m4a_cmos_pad_"):
                pad = d.get("pad", []); prb = d.get("pad_r", [])
                vov = 3.30 if "tt" in tag or "fs" in tag or "sf" in tag else (2.97 if "ss" in tag else 3.63)
                v_prb = at_time("pad_r", 25e-9)
                rout = (vov - v_prb) / 5e-3 if v_prb is not None else 0
                v_hi = max(pad[i] for i in range(len(t)) if 10e-9 <= t[i] <= 30e-9)
                v_lo = min(pad[i] for i in range(len(t)) if 10e-9 <= t[i] <= 30e-9)
                # Direct pad output stage Hi-Z leakage at 48ns
                i_hiz = abs(at_time("X_PAD.R_dmp:1", 48e-9) or 0)
                info["metrics"] = {
                    "rout_ohm": round(rout, 2),
                    "v_hi_V": round(v_hi, 3),
                    "v_lo_V": round(v_lo, 3),
                    "hiz_pad_V": round(at_time("pad", 48e-9) or 0, 3),
                    "i_hiz_nA": round(i_hiz*1e9, 2),
                }

            elif tag.startswith("m4b_lvds_pad_"):
                pp = d.get("padp", []); pn = d.get("padn", [])
                def win_stats(t0, t1):
                    diffs = [pp[i]-pn[i] for i in range(len(t)) if t0 <= t[i] <= t1]
                    cms   = [0.5*(pp[i]+pn[i]) for i in range(len(t)) if t0 <= t[i] <= t1]
                    return (round(max(diffs)*1e3, 1), round(min(diffs)*1e3, 1), round(sum(cms)/len(cms), 3)) if diffs else (0,0,0)
                std_hi, std_lo, std_cm = win_stats(35e-9, 58e-9)
                lp_hi,  lp_lo,  lp_cm  = win_stats(85e-9, 108e-9)
                trm_hi, trm_lo, trm_cm = win_stats(128e-9, 148e-9)
                hiz_d, _, hiz_cm       = win_stats(170e-9, 179e-9)
                info["metrics"] = {
                    "std_vod_mV": [std_hi, std_lo], "std_vcm_V": std_cm,
                    "lp_vod_mV":  [lp_hi,  lp_lo],  "lp_vcm_V":  lp_cm,
                    "trm_vod_mV": [trm_hi, trm_lo], "trm_vcm_V": trm_cm,
                    "hiz_vod_mV": hiz_d,
                }

            elif tag.startswith("m4c_clk_rx_"):
                co = d.get("clk_out", []); iv = d.get("V_v33:p", [])
                act = [co[i] for i in range(len(t)) if 16e-9 <= t[i] <= 38e-9]
                i_shdn = abs(at_time("V_v33:p", 58e-9) or 0)
                info["metrics"] = {
                    "swing_V": round((max(act)-min(act)) if act else 0, 3),
                    "i_shdn_uA": round(i_shdn*1e6, 3),
                }

        elif tag == "m2_clk_dcs_jitter_tt":
            # Parse Jee / jitter from pnoise log or pnoise1.pnoise
            m_j = re.search(r"Jee.*?=\s*([0-9.eE+-]+)", ltxt)
            # Also parse psfascii pnoise1.pnoise.tdnoise or pnoise1.pnoise
            pfiles = [f for f in os.listdir(rdir) if "pnoise" in f] if os.path.isdir(rdir) else []
            v_int_sq = 0.0
            slew_v_s = None
            # Integrate noise PSD from pnoise file if present
            for pf in pfiles:
                ptxt = open(os.path.join(rdir, pf), errors="replace").read()
                mm = re.search(r"VALUE\s*\n(.*)\nEND", ptxt, re.S)
                if not mm: continue
                freqs, outs = [], []
                for ln in mm.group(1).splitlines():
                    p = ln.strip().split()
                    if len(p) >= 2 and p[0] == '"freq"':
                        try: freqs.append(float(p[1]))
                        except ValueError: pass
                    elif len(p) >= 2 and p[0] == '"out"':
                        try: outs.append(float(p[1]))
                        except ValueError: pass
                if len(freqs) > 2 and len(freqs) == len(outs):
                    # trapezoidal integral of out^2 df
                    for i in range(1, len(freqs)):
                        v_int_sq += 0.5 * (outs[i]**2 + outs[i-1]**2) * (freqs[i] - freqs[i-1])
                    info["metrics"]["pnoise_file"] = pf
                    info["metrics"]["v_rms_mV"] = round(math.sqrt(v_int_sq)*1e3, 4)
            # Compute edge slew from pss1.fd.pss or pss1.td.pss
            pss_td = os.path.join(rdir, "pss1.td.pss")
            if os.path.exists(pss_td):
                pd = parse_psf_ascii_tran(pss_td)
                pt = pd.get("time", []); pco = pd.get("clk_out", [])
                for i in range(1, len(pt)):
                    if pco[i-1] < 1.65 <= pco[i]:
                        slew_v_s = (pco[i] - pco[i-1]) / (pt[i] - pt[i-1])
                        break
            if slew_v_s and v_int_sq > 0:
                j_fs = (math.sqrt(v_int_sq) / slew_v_s) * 1e15
                info["metrics"]["slew_V_ns"] = round(slew_v_s * 1e-9, 2)
                info["metrics"]["rms_jitter_fs"] = round(j_fs, 2)

        res["benches"][tag] = info

    res["summary"] = {
        "total_benches": len(tags),
        "total_err": total_err,
        "total_17237": total_17237,
        "total_soa": total_soa,
    }
    out_j = os.path.join(work, "item1_macros_audit.json")
    open(out_j, "w").write(json.dumps(res, indent=2) + "\n")
    print(json.dumps(res, indent=2))

if __name__ == "__main__":
    work = sys.argv[1] if len(sys.argv) > 1 else "/home/anqi/workspace/anqi/google/item1_macros_work"
    tags = gen_benches(work)
    print(f"Generated {len(tags)} Item-1 macro signoff benches.")
    with concurrent.futures.ThreadPoolExecutor(max_workers=12) as ex:
        for tag, rc, logf, rdir in ex.map(run_one, [(work, t) for t in tags]):
            print(f"  [{tag}] rc={rc}")
    audit_all(work, tags)
