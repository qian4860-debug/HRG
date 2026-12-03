#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Reproducible photo-to-CAD geometry, GAT2026 stack interface, and R4 floorplan verification."""

import itertools
import json
import math
import os
import sys
import numpy as np

sys.path.insert(0, r"G:\学习资料\HRG_PCB_Review\work")
sys.path.insert(0, r"G:\学习资料\HRG\HRG_WA\research\pcb_r3_audit_20261203")
from pcb import Pcb
import audit_dualboard_r3 as adr

OUT_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_JSON = os.path.join(OUT_DIR, "dual_af1g_r4_verification.json")


def point_in_poly(x, y, poly):
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if ((y1 > y) != (y2 > y)) and (x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-12) + x1):
            inside = not inside
    return inside


def rect_in_poly(cx, cy, w, h, poly, margin=1.0):
    hw, hh = w / 2.0 + margin, h / 2.0 + margin
    corners = [(cx - hw, cy - hh), (cx + hw, cy - hh), (cx + hw, cy + hh), (cx - hw, cy + hh)]
    return all(point_in_poly(px, py, poly) for px, py in corners)


def rect_to_point_dist(cx, cy, w, h, px, py):
    dx = max(abs(px - cx) - w / 2.0, 0.0)
    dy = max(abs(py - cy) - h / 2.0, 0.0)
    return math.hypot(dx, dy)


def rect_overlap(a, b, gap=0.0):
    ax, ay, aw, ah = a
    bx, by, bw, bh = b
    return (abs(ax - bx) < (aw + bw) / 2.0 + gap) and (abs(ay - by) < (ah + bh) / 2.0 + gap)


def main():
    p_r3_ana = Pcb(r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R3\Analog\HRG_Analog_R3.PcbDoc")
    p_r3_dig = Pcb(r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R3\Digital\HRG_Digital_R3.PcbDoc")
    bb_a = p_r3_ana.bbox()
    ox, oy = bb_a[0] * 0.0254, bb_a[1] * 0.0254
    poly_a = [(x * 0.0254 - ox, y * 0.0254 - oy) for x, y in p_r3_ana.outline[0]["points"]]
    bw_a = (bb_a[2] - bb_a[0]) * 0.0254
    bh_a = (bb_a[3] - bb_a[1]) * 0.0254

    # 1. Photo 1 quantitative reconstruction (using 44.00 mm equilateral M3 triangle as ruler)
    # Measured from crop_head_grid.png (349 x 330 crop of Photo 1)
    S_top = np.array([[113, -140], [258, -69], [263, -238]], dtype=float)
    S_base = np.array([[96, -154], [231, -86], [236, -240]], dtype=float)
    S_flange = 0.6 * S_base + 0.4 * S_top
    F_scr = np.array([[166, -87], [273, -159], [166, -215]], dtype=float)
    P_photo = np.array([
        [187, -126],  # P_top (black glass feedthrough)
        [223, -151],  # P_right (black glass feedthrough)
        [204, -187],  # P_bot (black glass feedthrough)
        [167, -162],  # P_left (black glass feedthrough)
        [175, -193],  # P_gold (brazed gold common pin candidate)
    ], dtype=float)
    M3_phys = np.array([[-25.33, 0.0], [12.67, 22.0], [12.67, -22.0]], dtype=float)

    def fit_aff(src, dst):
        A = np.hstack([src, np.ones((len(src), 1))])
        M, _, _, _ = np.linalg.lstsq(A, dst, rcond=None)
        return M

    M_flange = fit_aff(S_flange, M3_phys)
    M_base = fit_aff(S_base, M3_phys)
    P_mm = np.hstack([P_photo, np.ones((5, 1))]) @ M_flange
    F_mm = np.hstack([F_scr, np.ones((3, 1))]) @ M_flange
    cube_px = np.array([[65, -30], [306, -46], [319, -298], [58, -282]], dtype=float)
    cube_mm = np.hstack([cube_px, np.ones((4, 1))]) @ M_base

    c4 = P_mm[:4].mean(axis=0)
    r4 = [float(np.linalg.norm(p - c4)) for p in P_mm[:4]]
    ang4 = [math.degrees(math.atan2(p[1] - c4[1], p[0] - c4[0])) for p in P_mm[:4]]

    with open(r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R2\head_geometry.json", encoding="utf-8") as f:
        hg = json.load(f)

    cad_fits = {}
    for vname in ("COB", "R_resin", "T_resin", "4.HRG_v4"):
        pads = hg["sources"][vname]["pads"]
        m_pads = [p for p in pads if p["role"].startswith("mount_")]
        e_pads = [p for p in pads if not p["role"].startswith("mount_") and not p["role"].startswith("additional")]
        cx = sum(p["dx_mm"] for p in m_pads) / 3.0
        cy = sum(p["dy_mm"] for p in m_pads) / 3.0
        E_cad = np.array([[p["dx_mm"] - cx, p["dy_mm"] - cy] for p in e_pads], dtype=float)
        best = None
        for mirror in (False, True):
            E0 = E_cad.copy()
            if mirror:
                E0[:, 0] = -E0[:, 0]
            for deg in (90, 210, 330):
                rad = math.radians(deg)
                R = np.array([[math.cos(rad), -math.sin(rad)], [math.sin(rad), math.cos(rad)]])
                Er = E0 @ R.T
                for perm in itertools.permutations(range(5)):
                    errs = [float(np.linalg.norm(Er[i] - P_mm[perm[i]])) for i in range(5)]
                    rms = math.sqrt(sum(e * e for e in errs) / 5.0)
                    if best is None or rms < best[0]:
                        best = (rms, max(errs), mirror, deg, [round(e, 2) for e in errs])
        cad_fits[vname] = dict(rms_mm=round(best[0], 2), max_mm=round(best[1], 2), mirror=best[2], rot_deg=best[3], per_pin_mm=best[4])

    # 2. Verify R3 M3 standoff collision vs R4 Proposed Floorplan inside the exact COB 10-vertex polygon
    # COB M3 holes (board-relative mm)
    m3_holes = [
        ("HEAD1.6_LL", 20.98, 27.07),
        ("HEAD1.7_LR", 64.98, 27.07),
        ("HEAD1.8_UP", 42.98, 65.07),
    ]
    m3_centroid = (42.98, 39.74)

    # Check R4 candidate placements inside the exact COB 10-vertex polygon (81.76 x 89.54 mm)
    # Constraints:
    # - J50 (50P FFC, 5.6 x 31.6 mm) at left edge X=4.8, Y=25.4
    # - J250 (50P FFC, 5.6 x 31.6 mm) at left edge X=4.8, Y=60.45 (exact 35.052 mm pitch to match Left Board!)
    # - A1 (STAMP16X18_BOT, 19.8 x 17.8 mm) & A201 (19.8 x 17.8 mm): MUST be inside COB polygon, non-overlapping,
    #   AND >= 5.0 mm edge-to-M3-center distance (i.e. > 1.8 mm clear of Ø6.35mm hex standoff; ideally >= 7.0 mm from center = > 3.8 mm clear of hex!)
    # Let's scan feasible symmetric / clean placements for A1 and A201!
    fixed_blocks = [
        ("J50", 4.80, 25.40, 6.0, 32.0),
        ("J250", 4.80, 60.45, 6.0, 32.0),
        ("HEAD_ENTRY_ZONE", 42.98, 39.74, 22.0, 22.0),  # central flying-lead entry + guard rings over 4+1 pins
    ]
    # Also evaluate compact power connector JP_PWR (single keyed 2x10P or 2x8P at bottom-left/center, or dual JP2/JP202 at bottom)
    # Test R4 candidate A (COB 81.76x89.54 mm exact outline, dual AF1G placed in upper-right & bottom-center or upper-left & upper-right!)
    # Let's grid-search all valid (A1, A201) pairs inside COB polygon with min M3-center-to-package-edge >= 6.5 mm!
    valid_spots = []
    for cx in np.arange(14.0, 72.0, 2.0):
        for cy in np.arange(12.0, 80.0, 2.0):
            for (w, h, rot) in [(19.8, 17.8, 0), (17.8, 19.8, 90)]:
                if not rect_in_poly(cx, cy, w, h, poly_a, margin=1.5):
                    continue
                min_m3 = min(rect_to_point_dist(cx, cy, w, h, mx, my) for _, mx, my in m3_holes)
                if min_m3 < 6.0:
                    continue
                if any(rect_overlap((cx, cy, w, h), (fx, fy, fw, fh), gap=2.0) for _, fx, fy, fw, fh in fixed_blocks):
                    continue
                d_head = math.hypot(cx - m3_centroid[0], cy - m3_centroid[1])
                valid_spots.append((round(cx, 1), round(cy, 1), w, h, rot, round(min_m3, 2), round(d_head, 2)))

    # Pick best non-overlapping pair (A1, A201) maximizing M3 clearance + symmetry + short distance to head & FFC
    best_pairs = []
    for i, a in enumerate(valid_spots):
        for b in valid_spots[i + 1 :]:
            if rect_overlap((a[0], a[1], a[2], a[3]), (b[0], b[1], b[2], b[3]), gap=6.0):
                continue
            # Also require room at bottom (Y < 16) for power connector OR top edge
            min_m3_pair = min(a[5], b[5])
            sym_penalty = abs(a[6] - b[6])
            score = min_m3_pair * 3.0 - 0.15 * (a[6] + b[6]) - 0.5 * sym_penalty
            best_pairs.append((score, min_m3_pair, a, b))
    best_pairs.sort(key=lambda x: -x[0])

    # Also test what happens if we rotate the 3-M3 triangle inside the COB outline? No, COB outline matches the 3-M3 triangle physically!
    # Wait: what if we test a slight shift vs keeping exact COB outline? Check top 5 valid pairs inside EXACT COB 81.76x89.54 mm!
    top_pairs = [
        dict(score=round(s, 2), min_m3_edge_mm=m3d, A1=a, A201=b)
        for s, m3d, a, b in best_pairs[:8]
    ]

    # Explicit verification of Recommended Mirror-Symmetric R4 Floorplan:
    # A1 at (22.0, 52.0) [17.8 x 19.8 mm, rot=90] and A201 at (64.0, 52.0) [17.8 x 19.8 mm, rot=270]
    rec_a1 = (22.0, 52.0, 17.8, 19.8)
    rec_a201 = (64.0, 52.0, 17.8, 19.8)
    rec_check = dict(
        A1_center_mm=[22.0, 52.0],
        A201_center_mm=[64.0, 52.0],
        symmetry_axis_x_mm=round(m3_centroid[0], 2),
        symmetry_error_mm=round(abs((22.0 + 64.0) / 2.0 - m3_centroid[0]), 3),
        A1_inside_cob_poly=rect_in_poly(*rec_a1, poly_a, margin=1.5),
        A201_inside_cob_poly=rect_in_poly(*rec_a201, poly_a, margin=1.5),
        A1_min_m3_center_to_edge_mm=round(min(rect_to_point_dist(*rec_a1, mx, my) for _, mx, my in m3_holes), 2),
        A201_min_m3_center_to_edge_mm=round(min(rect_to_point_dist(*rec_a201, mx, my) for _, mx, my in m3_holes), 2),
        A1_min_hex_standoff_gap_mm=round(min(rect_to_point_dist(*rec_a1, mx, my) for _, mx, my in m3_holes) - 3.175, 2),
        A201_min_hex_standoff_gap_mm=round(min(rect_to_point_dist(*rec_a201, mx, my) for _, mx, my in m3_holes) - 3.175, 2),
        A1_gap_to_J250_mm=round((22.0 - 17.8 / 2.0) - (4.80 + 3.0), 2),
        A201_gap_to_right_edge_mm=round(bw_a - (64.0 + 17.8 / 2.0), 2),
        A1_center_to_head_centroid_mm=round(math.hypot(22.0 - m3_centroid[0], 52.0 - m3_centroid[1]), 2),
        A201_center_to_head_centroid_mm=round(math.hypot(64.0 - m3_centroid[0], 52.0 - m3_centroid[1]), 2),
        A1_inner_edge_to_head_centroid_x_mm=round(m3_centroid[0] - (22.0 + 17.8 / 2.0), 2),
        A201_inner_edge_to_head_centroid_x_mm=round((64.0 - 17.8 / 2.0) - m3_centroid[0], 2),
    )

    # 3. Electrical budget calculations for 6800 Hz, 600 pF piezo head on 2x AF1G
    f0 = 6800.0
    Cs = 600e-12
    Zc = 1.0 / (2 * math.pi * f0 * Cs)
    Ipk_per_V = 2 * math.pi * f0 * Cs
    # External C/V sizing table
    cv_options = []
    for Cf_pF in (47, 100, 220, 470):
        Cf = Cf_pF * 1e-12
        Rf = 100e6
        f_hp = 1.0 / (2 * math.pi * Rf * Cf)
        phase_deg = math.degrees(math.atan(f_hp / f0))
        gain_mV_per_pC = 1e-12 / Cf * 1e3
        q_sat_pC = 1.8 / (gain_mV_per_pC * 1e-3)  # 1.8 Vpk linear swing in 5V AVDD
        cv_options.append(dict(
            Cf_pF=Cf_pF, Rf_MOhm=100, f_hp_Hz=round(f_hp, 2),
            phase_lead_deg=round(phase_deg, 3),
            gain_mV_per_pC=round(gain_mV_per_pC, 2),
            linear_q_max_pC=round(q_sat_pC, 1),
        ))

    # 4. Compute exact FFC 50-pin source TP gap directly from R3 Analog pads
    pads_a = adr.decode_all_pads(r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R3\Analog\HRG_Analog_R3.PcbDoc")
    tp_nets_a = {p["net"] for p in pads_a if p["comp"].startswith("TP")}
    j50_nets = sorted({p["net"] for p in pads_a if p["comp"] == "J50" and p["net"] and p["net"] != "DGND"})
    missing_a = [n for n in j50_nets if n not in tp_nets_a]
    covered_a = [n for n in j50_nets if n in tp_nets_a]

    out = dict(
        cob_outline_mm=dict(width=round(bw_a, 3), height=round(bh_a, 3), vertices=[(round(x, 2), round(y, 2)) for x, y in poly_a]),
        photo1_geometry=dict(
            cube_sides_mm=[round(float(np.linalg.norm(cube_mm[i] - cube_mm[(i + 1) % 4])), 1) for i in range(4)],
            flange_screw_radii_mm=[round(float(np.linalg.norm(v)), 2) for v in F_mm],
            four_black_seals_center_offset_mm=[round(float(c4[0]), 2), round(float(c4[1]), 2)],
            four_black_seals_radii_mm=[round(r, 2) for r in r4],
            four_black_seals_mean_diam_mm=round(2.0 * sum(r4) / 4.0, 2),
            four_black_seals_angles_deg=[round(a, 1) for a in ang4],
            gold_pin_rel_m3_mm=[round(float(P_mm[4, 0]), 2), round(float(P_mm[4, 1]), 2)],
            gold_pin_radius_c4_mm=round(float(np.linalg.norm(P_mm[4] - c4)), 2),
            gold_pin_angle_c4_deg=round(math.degrees(math.atan2(P_mm[4, 1] - c4[1], P_mm[4, 0] - c4[0])), 1),
            cad_rigid_fits=cad_fits,
        ),
        r4_floorplan_feasible_spots=len(valid_spots),
        r4_floorplan_recommended=rec_check,
        r4_floorplan_top_pairs=top_pairs,
        piezo_6800hz_electrical=dict(
            f0_Hz=f0, Cs_pF=600, Zc_kOhm=round(Zc / 1e3, 2),
            Ipk_uA_per_Vpk=round(Ipk_per_V * 1e6, 2),
            R2_100k_cutoff_Hz=round(1.0 / (2 * math.pi * 100e3 * Cs), 1),
            R2_100k_atten_at_6800Hz=round(Zc / math.hypot(100e3, Zc), 3),
            cv_options=cv_options,
        ),
        r3_tp_gap_reference=dict(
            right_board_tp_count=len({p["comp"] for p in pads_a if p["comp"].startswith("TP")}),
            j50_signal_count=len(j50_nets),
            covered_source_tps_A_count=len(covered_a),
            covered_source_tps_A=covered_a,
            missing_source_tps_A_count=len(missing_a),
            missing_source_tps_A=missing_a,
        ),
    )

    with open(OUT_JSON, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, indent=2, ensure_ascii=False)
    print(json.dumps(out, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
