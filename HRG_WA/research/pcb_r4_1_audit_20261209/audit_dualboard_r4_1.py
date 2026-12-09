#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Independent deep binary CAD, routability, stub-length, 3D chirality & analog Bode stability audit for DualBoard R4.1."""

import cmath
import collections
import json
import math
import os
import struct
import sys

R41_DIR = r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R4_1"
WORK_LIB = r"G:\学习资料\HRG_PCB_Review\work"
R4_AUDIT_DIR = r"G:\学习资料\HRG\HRG_WA\research\pcb_r4_audit_20261206"
OUT_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_JSON = os.path.join(OUT_DIR, "r4_1_audit_summary.json")

sys.path.insert(0, WORK_LIB)
sys.path.insert(0, R4_AUDIT_DIR)
from ole import OleFile  # noqa: E402
from altium import parse_kv  # noqa: E402
import audit_dualboard_r4 as r4aud  # noqa: E402


def pad_bbox(p, ox, oy):
    ang = math.radians(p["rot"])
    ca, sa = abs(math.cos(ang)), abs(math.sin(ang))
    hw = (p["sx_mm"] * ca + p["sy_mm"] * sa) / 2.0
    hh = (p["sx_mm"] * sa + p["sy_mm"] * ca) / 2.0
    x, y = p["x_mm"] - ox, p["y_mm"] - oy
    return (x - hw, y - hh, x + hw, y + hh)


def det3(a, b, c):
    return (
        a[0] * (b[1] * c[2] - b[2] * c[1])
        - a[1] * (b[0] * c[2] - b[2] * c[0])
        + a[2] * (b[0] * c[1] - b[1] * c[0])
    )


def unit_xy(p1, p2):
    dx, dy = p2["x_mm"] - p1["x_mm"], p2["y_mm"] - p1["y_mm"]
    L = math.hypot(dx, dy) or 1.0
    return (round(dx / L, 3), round(dy / L, 3), 0.0)


def pt_seg_dist(px, py, x1, y1, x2, y2):
    dx, dy = x2 - x1, y2 - y1
    l2 = dx * dx + dy * dy
    t = 0.0 if l2 == 0 else max(0.0, min(1.0, ((px - x1) * dx + (py - y1) * dy) / l2))
    return math.hypot(px - (x1 + t * dx), py - (y1 + t * dy))


def run_analog_bode_audit():
    """Exact Bode loop-gain, closed-loop peaking, Zout(6.8 kHz) & crosstalk audit using TI OPA192/OPA2192 model."""
    A0 = 2e6  # 126 dB
    wp1 = 2.0 * math.pi * 5.0  # GBW = 10 MHz
    wp2 = 2.0 * math.pi * 25e6  # ~68 deg bare unity-gain PM
    Ro = 375.0  # TI OPA192 mid-band open-loop output impedance (Fig. 31)
    Cin = 8.5e-12  # ~6.5 pF IC + 2.0 pF PCB pad

    def A_ol(f):
        s = 1j * 2.0 * math.pi * f
        return A0 / ((1.0 + s / wp1) * (1.0 + s / wp2))

    # 1. U401 VCM_HEAD dual-feedback sweep
    u401_cases = []
    for label, cf_nf, r_fb, r_iso, cl_uf in [
        ("R4.1_C425_only_1nF_CL10.1uF", 1.0, 10e3, 22.0, 10.1),
        ("R4.1_default_48nF_CL10.1uF", 48.0, 10e3, 22.0, 10.1),
        ("R4.1_default_48nF_X7R_derated_6uF", 48.0, 10e3, 22.0, 6.0),
        ("Recommended_100nF_CL10.1uF", 100.0, 10e3, 22.0, 10.1),
        ("Recommended_R425_100k_C425_10nF_C0G", 10.0, 100e3, 22.0, 10.1),
    ]:
        Cf = cf_nf * 1e-9
        CL = cl_uf * 1e-6
        esr = 0.02
        freqs = [10.0 * (3e6) ** (i / 1500.0) for i in range(1501)]
        prev = None
        crossings = []
        peak_db, peak_f = -999.0, 0.0
        for f in freqs:
            s = 1j * 2.0 * math.pi * f
            Z_L = 1.0 / (s * CL) + esr
            Z_b = r_iso + Z_L
            alpha_L = Z_L / Z_b
            Y_in = s * Cf + 1.0 / r_fb + s * Cin
            beta_op = (s * Cf + alpha_L / r_fb) / Y_in
            Y_op = 1.0 / Z_b + s * Cf * (1.0 - beta_op)
            H_st = 1.0 / (1.0 + Ro * Y_op)
            T = A_ol(f) * H_st * beta_op
            H_cl = (A_ol(f) * H_st * alpha_L) / (1.0 + T)
            db = 20.0 * math.log10(max(abs(H_cl), 1e-12))
            if db > peak_db:
                peak_db, peak_f = db, f
            m, ph = abs(T), math.degrees(cmath.phase(T))
            if prev and prev[1] >= 1.0 and m < 1.0:
                pm = ph + 180.0 if ph < 0 else ph - 180.0
                crossings.append([round(f / 1e3, 1), round(pm, 1)])
            prev = (f, m, ph)

        # Exact closed-loop Zout at 6.8 kHz
        f0 = 6800.0
        s0 = 1j * 2.0 * math.pi * f0
        A0_f0 = A_ol(f0)
        Z_L0 = 1.0 / (s0 * CL) + esr
        a11 = -s0 * Cf
        a12 = s0 * Cf + 1.0 / r_fb + s0 * Cin
        b1 = 1.0 / r_fb
        a21 = 1.0 / Ro + 1.0 / r_iso + s0 * Cf
        a22 = A0_f0 / Ro - s0 * Cf
        b2 = 1.0 / r_iso
        det = a11 * a22 - a12 * a21
        V_op = (b1 * a22 - a12 * b2) / det
        V_fb = (a11 * b2 - b1 * a21) / det
        I_t = 1.0 / Z_L0 + (1.0 - V_op) / r_iso + (1.0 - V_fb) / r_fb
        Z_out = abs(1.0 / I_t)
        xt_1x_db = 20.0 * math.log10(25.64e-6 * Z_out)
        xt_4x_r413_1k_db = 20.0 * math.log10(250.0e-6 * Z_out)
        xt_4x_cv_out_db = xt_4x_r413_1k_db + 20.0 * math.log10(6.0)  # 600pF / 100pF C/V gain = 6x
        u401_cases.append(
            dict(
                case=label,
                cf_nf=cf_nf,
                r_fb_kohm=round(r_fb / 1e3, 1),
                cl_uf=cl_uf,
                crossings_khz_pm_deg=crossings,
                closed_loop_peak_db=round(peak_db, 2),
                closed_loop_peak_khz=round(peak_f / 1e3, 2),
                zout_6800hz_ohm=round(Z_out, 3),
                vcm_crosstalk_1x_db=round(xt_1x_db, 1),
                vcm_crosstalk_4x_r413_1k_db=round(xt_4x_r413_1k_db, 1),
                cv_out_feedthrough_4x_r413_1k_db=round(xt_4x_cv_out_db, 1),
            )
        )

    # 2. U402 OPA2192 stability sweep across R415 = 47, 82, 100 Ohm
    u402_cases = []
    for riso in (47.0, 82.0, 100.0):
        row = dict(r415_ohm=riso, phase_6800hz_600pf_deg=round(-math.degrees(math.atan(2 * math.pi * 6800 * riso * 600e-12)), 3))
        for mname, Rf, Rg, Cfb in [
            ("1x_Rf0", 0.0, 1e15, 0.0),
            ("4x_3k01_1k00_18pF", 3010.0, 1000.0, 18e-12),
            ("4x_10k_3k32_6p8pF", 10000.0, 3320.0, 6.8e-12),
        ]:
            for cl_pf in (600, 1200):
                cl = cl_pf * 1e-12
                freqs = [100.0 * (1e6) ** (i / 1500.0) for i in range(1501)]
                prev = None
                pm_val = None
                x_mhz = None
                for f in freqs:
                    s = 1j * 2.0 * math.pi * f
                    ZL = riso + 1.0 / (s * cl)
                    if Rf == 0.0:
                        beta = 1.0
                        Yfb = s * Cin
                    else:
                        Zf = Rf / (1.0 + s * Rf * Cfb)
                        Zg = Rg / (1.0 + s * Rg * Cin)
                        beta = Zg / (Zf + Zg)
                        Yfb = 1.0 / (Zf + Zg)
                    T = A_ol(f) * (1.0 / (1.0 + Ro * (1.0 / ZL + Yfb))) * beta
                    m, ph = abs(T), math.degrees(cmath.phase(T))
                    if prev and prev[1] >= 1.0 and m < 1.0:
                        pm_val = round(ph + 180.0 if ph < 0 else ph - 180.0, 1)
                        x_mhz = round(f / 1e6, 2)
                    prev = (f, m, ph)
                row[f"{mname}_CL{cl_pf}pF"] = dict(xover_mhz=x_mhz, pm_deg=pm_val)
        u402_cases.append(row)

    return dict(u401_vcm_head=u401_cases, u402_drive_buffer=u402_cases)


def main():
    ana_pcb_path = os.path.join(R41_DIR, "Analog", "HRG_Analog_R4_1.PcbDoc")
    dig_pcb_path = os.path.join(R41_DIR, "Digital", "HRG_Digital_R4_1.PcbDoc")

    ana = r4aud.inspect_pcb(ana_pcb_path, "Analog_R4_1")
    dig = r4aud.inspect_pcb(dig_pcb_path, "Digital_R4_1")
    ana_sch = r4aud.parse_all_schematics(os.path.join(R41_DIR, "Analog"))
    dig_sch = r4aud.parse_all_schematics(os.path.join(R41_DIR, "Digital"))

    apads, dpads = ana["_pads"], dig["_pads"]
    ap, dp = ana["_pcb"], dig["_pcb"]
    ox_a, oy_a = ana["origin_mm"]
    ox_d, oy_d = dig["origin_mm"]

    ana_pm = collections.defaultdict(dict)
    for p in apads:
        if p["comp"]:
            ana_pm[p["comp"]][p["num"]] = p["net"]
    dig_pm = collections.defaultdict(dict)
    for p in dpads:
        if p["comp"]:
            dig_pm[p["comp"]][p["num"]] = p["net"]

    # 1. Verify ALL R4 P0/P1 fixes
    # (a) DC3 3D chirality
    j411_p = {p["num"]: p for p in dpads if p["comp"] == "J411"}
    jp2_p = {p["num"]: p for p in apads if p["comp"] == "JP2"}
    v_j411 = unit_xy(j411_p["1"], j411_p["19"])
    v_jp2 = unit_xy(jp2_p["1"], jp2_p["19"])
    det_j411 = round(det3((0.0, 1.0, 0.0), (0.0, 0.0, 1.0), v_j411), 3)
    det_jp2 = round(det3((0.0, 0.0, 1.0), (0.0, -1.0, 0.0), v_jp2), 3)
    pwr_pin_mismatches = []
    for k in range(1, 21):
        # Since det_j411 == det_jp2 == -1.0, standard 1:1 FC-20P maps pin k <-> pin k
        l1, r1 = dig_pm["J411"].get(str(k), ""), ana_pm["JP2"].get(str(k), "")
        l2, r2 = dig_pm["J412"].get(str(k), ""), ana_pm["JP202"].get(str(k), "")
        ok_a = (l1 == r1) or (k in (3, 7, 9, 11, 17) and ((k == 3 and l1 == "AV" and r1 == "A_AVDD") or (k == 7 and l1 == "REF" and r1 == "A_2V5Ref_EX") or (k == 9 and l1 == "NEG" and r1 == "A_-15") or (k == 11 and l1 == "POS" and r1 == "A_+15") or (k == 17 and l1 == "DV" and r1 == "A_DVDD"))) or (k in (5, 13, 15) and l1 == "")
        if not ok_a:
            pwr_pin_mismatches.append((k, l1, r1, l2, r2))

    # (b) Mechanical clearances on Analog_R4_1
    head_pads = [p for p in apads if p["comp"] == "HEAD1"]
    m3_pads = [p for p in head_pads if p["num"] in ("6", "7", "8")]
    m3_cx = sum(p["rx_mm"] for p in m3_pads) / 3.0
    m3_cy = sum(p["ry_mm"] for p in m3_pads) / 3.0

    bot_in_flange = [
        dict(comp=p["comp"], pad=p["num"], r_mm=round(math.hypot(p["rx_mm"] - m3_cx, p["ry_mm"] - m3_cy), 2))
        for p in apads
        if p["layer"] == 32 and math.hypot(p["rx_mm"] - m3_cx, p["ry_mm"] - m3_cy) < 22.0
    ]
    m3_invaders = []
    for mp in m3_pads:
        for p in apads:
            if p["comp"] == "HEAD1":
                continue
            d_edge = math.hypot(p["rx_mm"] - mp["rx_mm"], p["ry_mm"] - mp["ry_mm"]) - max(p["sx_mm"], p["sy_mm"]) / 2.0
            if d_edge < 5.0:
                m3_invaders.append(dict(m3=f"HEAD1.{mp['num']}", comp=p["comp"], pad=p["num"], d_edge_mm=round(d_edge, 2)))

    j50_sigs = sorted({v for k, v in ana_pm["J50"].items() if v and v != "DGND" and k.isdigit()})
    j250_sigs = sorted({v for k, v in ana_pm["J250"].items() if v and v != "DGND" and k.isdigit()})
    dig_in_44mm = {}
    for net in sorted(set(j50_sigs + j250_sigs + ["CLK_BUF_IN", "CLK_A_BUF", "CLK_B_BUF", "A_NRST", "B_NRST"])):
        pts = [(p["rx_mm"], p["ry_mm"], p["comp"], p["num"]) for p in apads if p["net"] == net]
        hits = [t for t in pts if math.hypot(t[0] - m3_cx, t[1] - m3_cy) < 22.0]
        if hits:
            dig_in_44mm[net] = hits

    # FFC cross-board & source TP check
    ffc_a_err = [(n, 51 - n, ana_pm["J50"].get(str(n), ""), dig_pm["J1"].get(str(51 - n), "")) for n in range(1, 51) if ana_pm["J50"].get(str(n), "") != dig_pm["J1"].get(str(51 - n), "")]
    ffc_b_err = [(n, 51 - n, ana_pm["J250"].get(str(n), ""), dig_pm["J201"].get(str(51 - n), "")) for n in range(1, 51) if ana_pm["J250"].get(str(n), "") != dig_pm["J201"].get(str(51 - n), "")]
    tp_top_ana = {p["net"] for p in apads if p["comp"].startswith("TP") and p["layer"] == 1 and p["net"]}
    missing_tp_a = [n for n in j50_sigs if n not in tp_top_ana]
    missing_tp_b = [n for n in j250_sigs if n not in tp_top_ana]
    tp_bot_ana = [c["designator"] for c in ap.components if c["designator"].startswith("TP") and c["layer"] == "BOTTOM"]

    # ChargeInput_15mil coverage & RS2299 EP
    ci_rule = next((r for r in ana["rules"] if r["name"] == "ChargeInput_15mil"), {})
    expected_17 = ["HEAD_DS", "HEAD_SS", "Y_INPUT", "SIM_X", "SIM_Y", "CAL_A", "CAL_B", "SENSE_A", "SENSE_B", "A_DS+", "A_DS-", "A_SS+", "A_SS-", "B_DS+", "B_DS-", "B_SS+", "B_SS-"]
    missing_ci_nets = [n for n in expected_17 if f"InNet('{n}')" not in ci_rule.get("scope1", "")]
    rs2299_ep = {f"{p['comp']}.{p['num']}": p["net"] for p in apads if p["comp"] in ("U3", "U4", "U6", "U203", "U204", "U206") and p["num"] == "17"}

    # Key distances: HEAD1.2 -> A1.35, U403.6 -> C431.1, U401.4 -> R425/C425
    def pxy(pads, ox, oy, comp, num):
        p = next(x for x in pads if x["comp"] == comp and x["num"] == num)
        return (p["x_mm"] - ox, p["y_mm"] - oy)

    d_hfb_vrefp = round(math.hypot(*(a - b for a, b in zip(pxy(apads, ox_a, oy_a, "HEAD1", "2"), pxy(apads, ox_a, oy_a, "A1", "35")))), 3)
    d_u403_c431 = round(math.hypot(*(a - b for a, b in zip(pxy(apads, ox_a, oy_a, "U403", "6"), pxy(apads, ox_a, oy_a, "C431", "1")))), 3)
    d_u401_r425 = round(math.hypot(*(a - b for a, b in zip(pxy(apads, ox_a, oy_a, "U401", "4"), pxy(apads, ox_a, oy_a, "R425", "2")))), 3)
    d_u401_c425 = round(math.hypot(*(a - b for a, b in zip(pxy(apads, ox_a, oy_a, "U401", "4"), pxy(apads, ox_a, oy_a, "C425", "2")))), 3)

    # 2. NEW R4.1 LAYOUT & ROUTABILITY AUDIT
    # (a) J250 <-> A1 fanout slit
    j250_sig_x1 = max(pad_bbox(p, ox_a, oy_a)[2] for p in apads if p["comp"] == "J250" and p["num"].isdigit())
    j250_y0 = min(pad_bbox(p, ox_a, oy_a)[1] for p in apads if p["comp"] == "J250" and p["num"].isdigit())
    j250_y1 = max(pad_bbox(p, ox_a, oy_a)[3] for p in apads if p["comp"] == "J250" and p["num"].isdigit())
    a1_x0 = min(pad_bbox(p, ox_a, oy_a)[0] for p in apads if p["comp"] == "A1")
    a1_y0 = min(pad_bbox(p, ox_a, oy_a)[1] for p in apads if p["comp"] == "A1")
    a1_y1 = max(pad_bbox(p, ox_a, oy_a)[3] for p in apads if p["comp"] == "A1")
    j250_pins_blocked = sum(1 for p in apads if p["comp"] == "J250" and p["num"].isdigit() and a1_y0 <= (p["y_mm"] - oy_a) <= a1_y1)
    a201_x1 = max(pad_bbox(p, ox_a, oy_a)[2] for p in apads if p["comp"] == "A201")
    u205_x1 = max(pad_bbox(p, ox_a, oy_a)[2] for p in apads if p["comp"] == "U205")

    # (b) Long TP stubs & digital TPs exiled into South-East analog/power zone
    net_nontp = collections.defaultdict(list)
    for p in apads:
        if not p["comp"].startswith("TP") and p["net"]:
            net_nontp[p["net"]].append((p["x_mm"] - ox_a, p["y_mm"] - oy_a, p["comp"], p["num"]))
    tp_stubs = []
    se_dig_tps = []
    for p in apads:
        if p["comp"].startswith("TP") and p["num"] == "1" and p["net"] not in ("", "AGND", "DGND"):
            tx, ty = p["x_mm"] - ox_a, p["y_mm"] - oy_a
            others = net_nontp.get(p["net"], [])
            if others:
                dmin, nx, ny, nc, npn = min((math.hypot(tx - x, ty - y), x, y, c, n) for x, y, c, n in others)
                rec = dict(tp=p["comp"], net=p["net"], tp_xy=[round(tx, 1), round(ty, 1)], d_nearest_mm=round(dmin, 1), nearest=f"{nc}.{npn}@({nx:.1f},{ny:.1f})")
                tp_stubs.append(rec)
                if tx > 35.0 and ty < 38.0 and (
                    p["net"] in j50_sigs
                    or p["net"] in j250_sigs
                    or any(tok in p["net"] for tok in ("NRST", "RESET", "TDC", "SFD", "QFD", "DFD", "MISO", "MOSI", "CSN", "SCLK"))
                ):
                    se_dig_tps.append(rec)
    tp_stubs.sort(key=lambda x: x["d_nearest_mm"], reverse=True)
    se_dig_tps.sort(key=lambda x: (x["tp_xy"][1], x["tp_xy"][0]))

    # (c) Digital_R4_1 J2/J202 <-> R-row <-> J411 canyon & J412 <-> J3 whitespace
    j2_y1 = max(pad_bbox(p, ox_d, oy_d)[3] for p in dpads if p["comp"] == "J2" and p["num"].isdigit())
    r_bot_y0 = min(pad_bbox(p, ox_d, oy_d)[1] for p in dpads if p["comp"].startswith("R") and (p["y_mm"] - oy_d) < 13.0)
    r_bot_y1 = max(pad_bbox(p, ox_d, oy_d)[3] for p in dpads if p["comp"] in ("R12", "R13", "R14", "R15", "R16"))
    j411_c = next(c for c in dp.components if c["designator"] == "J411")
    j412_c = next(c for c in dp.components if c["designator"] == "J412")
    j411_y0 = j411_c["y"] * 0.0254 - oy_d - 4.40
    j412_y1 = j412_c["y"] * 0.0254 - oy_d + 4.40
    j3_y0 = min(pad_bbox(p, ox_d, oy_d)[1] for p in dpads if p["comp"] == "J3")
    p1_pad = next(p for p in dpads if p["comp"] == "P1")
    p1_chamfer_mm = round(4.06 / math.sqrt(2.0) - p1_pad["sx_mm"] / 2.0, 3)

    # 3. Analog Bode stability & crosstalk audit
    bode = run_analog_bode_audit()

    for d in (ana, dig):
        d.pop("_pcb", None)
        d.pop("_pads", None)

    summary = dict(
        analog_pcb=ana,
        digital_pcb=dig,
        sch_checks=dict(
            analog_placeholders=len(ana_sch["placeholders"]),
            digital_placeholders=len(dig_sch["placeholders"]),
            analog_x7r_cv=len(ana_sch["x7r_cv"]),
        ),
        r4_issue_closure=dict(
            p0_1_dc3_3d_chirality=dict(
                det_j411=det_j411,
                det_jp2=det_jp2,
                matched=(det_j411 == det_jp2),
                power_pin_mismatches=pwr_pin_mismatches,
            ),
            p0_4_routing=dict(
                analog_copper_tracks=ana["copper_tracks"],
                digital_copper_tracks=dig["copper_tracks"],
                analog_vias_bytes=ana["vias_bytes"],
                digital_vias_bytes=dig["vias_bytes"],
                analog_polys_bytes=ana["polygons_bytes"],
                digital_polys_bytes=dig["polygons_bytes"],
            ),
            p1_2_head_zone_clean=dict(
                digital_nets_in_44mm_count=len(dig_in_44mm),
                bottom_smd_in_44mm_count=len(bot_in_flange),
                m3_10mm_invaders_count=len(m3_invaders),
                head_fb_to_a1_vrefp_mm=d_hfb_vrefp,
            ),
            p1_3_clock_damping=dict(
                u403_pin6_to_c431_pin1_mm=d_u403_c431,
                u403_vcc_net=ana_pm["U403"].get("6", ""),
                r1_comment=ana_sch["comps"].get("R1", {}).get("comment", ""),
                r201_comment=ana_sch["comps"].get("R201", {}).get("comment", ""),
            ),
            p1_5_charge_rule_and_ep=dict(
                charge_input_15mil_missing_nets=missing_ci_nets,
                rs2299_ep_nets=rs2299_ep,
            ),
            ffc_and_tp=dict(
                ffc_a_mismatches=len(ffc_a_err),
                ffc_b_mismatches=len(ffc_b_err),
                missing_source_tp_a=len(missing_tp_a),
                missing_source_tp_b=len(missing_tp_b),
                bottom_tp_analog=len(tp_bot_ana),
            ),
            p2_4_digital_p1_p2=dict(
                pad_od_mm=round(p1_pad["sx_mm"], 2),
                hole_mm=round(p1_pad["hole_mm"], 3),
                chamfer_edge_clearance_mm=p1_chamfer_mm,
            ),
        ),
        new_r4_1_layout_and_routability_findings=dict(
            j250_to_a1_fanout_slit=dict(
                j250_sig_xmax_mm=round(j250_sig_x1, 2),
                a1_left_xmin_mm=round(a1_x0, 2),
                horizontal_copper_gap_mm=round(a1_x0 - j250_sig_x1, 2),
                overlap_y_range_mm=[round(max(j250_y0, a1_y0), 2), round(min(j250_y1, a1_y1), 2)],
                j250_pins_facing_a1_wall=j250_pins_blocked,
                a201_east_edge_margin_mm=round(ana["outline_mm"][0] - a201_x1, 2),
                u205_east_edge_margin_mm=round(ana["outline_mm"][0] - u205_x1, 3),
            ),
            analog_tp_stub_and_zoning_audit=dict(
                tp_stubs_gt_30mm_count=sum(1 for x in tp_stubs if x["d_nearest_mm"] >= 30.0),
                longest_20_tp_stubs=tp_stubs[:20],
                southeast_analog_zone_digital_tps_count=len(se_dig_tps),
                southeast_analog_zone_digital_tps=se_dig_tps,
            ),
            u401_fb_placement_mm=dict(
                u401_pin4_to_r425_pin2_mm=d_u401_r425,
                u401_pin4_to_c425_pin2_mm=d_u401_c425,
            ),
            digital_bottom_canyon=dict(
                j2_sig_ymax_mm=round(j2_y1, 2),
                r_row_ymin_mm=round(r_bot_y0, 2),
                r_row_ymax_mm=round(r_bot_y1, 2),
                j411_shroud_ymin_mm=round(j411_y0, 2),
                gap_j2_to_r_row_mm=round(r_bot_y0 - j2_y1, 2),
                gap_r_row_to_j411_mm=round(j411_y0 - r_bot_y1, 2),
                j412_shroud_ymax_mm=round(j412_y1, 2),
                j3_ymin_mm=round(j3_y0, 2),
                free_vertical_headroom_above_j412_mm=round(j3_y0 - j412_y1, 2),
            ),
        ),
        analog_bode_stability_and_crosstalk=bode,
    )

    with open(OUT_JSON, "w", encoding="utf-8", newline="\n") as f:
        json.dump(summary, f, indent=2, ensure_ascii=False)

    print(f"Wrote {OUT_JSON}")
    print(f"Analog: {ana['comp_total']} comps, {ana['pad_count']} pads, 6L/{ana['stackup']['v7_sum_mm']}mm, copper={ana['copper_tracks']}, clr<6mil={ana['pad_clearance_lt_6mil_count']}")
    print(f"Digital: {dig['comp_total']} comps, {dig['pad_count']} pads, 4L/{dig['stackup']['v7_sum_mm']}mm, copper={dig['copper_tracks']}, clr<6mil={dig['pad_clearance_lt_6mil_count']}")
    print(f"P0-1 DC3 chirality matched={det_j411==det_jp2} ({det_j411} vs {det_jp2}), pwr_mismatches={len(pwr_pin_mismatches)}")
    print(f"P1-2 head_44mm dig_nets={len(dig_in_44mm)}, bot_smd={len(bot_in_flange)}, m3_invaders={len(m3_invaders)}, HFB->VREFP={d_hfb_vrefp}mm")
    print(f"P1-3 U403->C431={d_u403_c431}mm, P1-5 missing_ci={len(missing_ci_nets)}, P2-4 P1_edge={p1_chamfer_mm}mm")
    print(f"NEW-1 J250<->A1 gap={round(a1_x0-j250_sig_x1,2)}mm (blocks {j250_pins_blocked}/50 pins), A201_east={round(ana['outline_mm'][0]-a201_x1,2)}mm, U205_east={round(ana['outline_mm'][0]-u205_x1,3)}mm")
    print(f"NEW-2 TP stubs >=30mm: {summary['new_r4_1_layout_and_routability_findings']['analog_tp_stub_and_zoning_audit']['tp_stubs_gt_30mm_count']}, SE digital TPs={len(se_dig_tps)}, max_stub={tp_stubs[0]['d_nearest_mm']}mm ({tp_stubs[0]['tp']} {tp_stubs[0]['net']})")
    print(f"NEW-3 Digital canyon: J2->R={round(r_bot_y0-j2_y1,2)}mm, R->J411={round(j411_y0-r_bot_y1,2)}mm, headroom above J412={round(j3_y0-j412_y1,2)}mm")
    print(f"NEW-4 U401 48nF peak={bode['u401_vcm_head'][1]['closed_loop_peak_db']}dB, Zout={bode['u401_vcm_head'][1]['zout_6800hz_ohm']}R, XT_1x={bode['u401_vcm_head'][1]['vcm_crosstalk_1x_db']}dB, XT_4x_CVout={bode['u401_vcm_head'][1]['cv_out_feedthrough_4x_r413_1k_db']}dB")
    print(f"NEW-5 U402 R415=47R 1x_PM={bode['u402_drive_buffer'][0]['1x_Rf0_CL600pF']['pm_deg']}deg vs R415=100R 1x_PM={bode['u402_drive_buffer'][2]['1x_Rf0_CL600pF']['pm_deg']}deg")


if __name__ == "__main__":
    main()
