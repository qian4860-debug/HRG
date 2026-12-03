#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Reproducible binary CAD & netlist audit for HRG_WA_Altium_DualBoard_R3."""

import collections
import json
import math
import os
import struct
import sys

R3_DIR = r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R3"
R0_ANA_PCB = r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R0\Analog\HRG_WA_Analog_R0.PcbDoc"
WORK_LIB = r"G:\学习资料\HRG_PCB_Review\work"
OUT_JSON = os.path.join(os.path.dirname(os.path.abspath(__file__)), "r3_audit_summary.json")

sys.path.insert(0, WORK_LIB)
from ole import OleFile  # noqa: E402
from altium import parse_text_records, parse_kv, num  # noqa: E402
from pcb import Pcb  # noqa: E402
import prims as prims_mod  # noqa: E402


def decode_all_pads(path):
    o = OleFile(path)
    nets = [parse_kv(r).get("NAME", "") for r in parse_text_records(o.read("Nets6/Data"))]
    comps = [parse_kv(r).get("SOURCEDESIGNATOR", "") for r in parse_text_records(o.read("Components6/Data"))]
    b = o.read("Pads6/Data")
    out = []
    i = 0
    n = len(b)
    while i + 65 < n:
        if b[i] != 2 or b[i + 2 : i + 5] != b"\x00\x00\x00":
            i += 1
            continue
        ln = b[i + 5]
        if not (1 <= ln <= 5):
            i += 1
            continue
        dsg = b[i + 6 : i + 6 + ln].decode("ascii", "ignore")
        if not dsg or not all(ch.isalnum() or ch in "_-" for ch in dsg):
            i += 1
            continue
        shift = ln - 1
        layer = b[i + 30 + shift]
        ni = struct.unpack_from("<H", b, i + 33 + shift)[0]
        ci = struct.unpack_from("<H", b, i + 37 + shift)[0]
        x, y, sx_top, sy_top, hole = struct.unpack_from("<iiiii", b, i + 43 + shift)
        if not (0.2e7 < x < 8.0e7 and 0.2e7 < y < 8.0e7):
            i += 1
            continue
        out.append(
            dict(
                num=dsg,
                layer=layer,
                net=nets[ni] if ni < len(nets) else "",
                comp=comps[ci] if ci < len(comps) else "",
                x=x / 1e4,
                y=y / 1e4,
                sx=sx_top / 1e4,
                sy=sy_top / 1e4,
                hole=hole / 1e4,
            )
        )
        i += 200
    return out


def extract_sch_values(folder):
    res = {}
    for fn in sorted(os.listdir(folder)):
        if not fn.endswith(".SchDoc"):
            continue
        o = OleFile(os.path.join(folder, fn))
        recs = [parse_kv(r) for r in parse_text_records(o.read("FileHeader"))]
        comps = {}
        for idx, r in enumerate(recs):
            if r.get("RECORD") == "1":
                comps[idx - 1] = {"sheet": fn, "lib": r.get("LIBREFERENCE", ""), "des": "", "comment": "", "params": {}}
        for r in recs:
            oi = int(num(r.get("OWNERINDEX"), -999))
            if oi in comps:
                if r.get("RECORD") == "34":
                    comps[oi]["des"] = r.get("TEXT", "")
                elif r.get("RECORD") == "41":
                    nm = r.get("NAME", "")
                    tx = r.get("TEXT", "")
                    if nm == "Comment":
                        comps[oi]["comment"] = tx
                    elif tx:
                        comps[oi]["params"][nm] = tx
        for c in comps.values():
            if c["des"]:
                res[c["des"]] = c
    return res


def extract_stackup(path):
    o = OleFile(path)
    kv = parse_kv(parse_text_records(o.read("Board6/Data"))[0])
    layers = []
    for i in range(0, 20):
        nm = kv.get(f"V9_STACK_LAYER{i}_NAME")
        if not nm:
            continue
        layers.append(
            {
                "index": i,
                "name": nm,
                "copper_thick": kv.get(f"V9_STACK_LAYER{i}_COPTHICK", ""),
                "diel_height": kv.get(f"V9_STACK_LAYER{i}_DIELHEIGHT", ""),
                "diel_material": kv.get(f"V9_STACK_LAYER{i}_DIELMATERIAL", ""),
            }
        )
    copper_layers = [l for l in layers if l["copper_thick"]]
    total_mil = 0.0
    for l in layers:
        for field in ("copper_thick", "diel_height"):
            v = l[field]
            if v.endswith("mil"):
                total_mil += float(v[:-3])
    return {
        "copper_layer_count": len(copper_layers),
        "copper_layers": [l["name"] for l in copper_layers],
        "total_thickness_mil": round(total_mil, 3),
        "total_thickness_mm": round(total_mil * 0.0254, 4),
        "stack_layers": layers,
    }


def load_readback_pins(path):
    comp_pins = collections.defaultdict(dict)
    net_pins = collections.defaultdict(list)
    cur = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            ps = line.strip().split("|")
            if ps[0] == "PROJECT":
                cur = ps[1]
            elif ps[0] == "PIN" and len(ps) == 4:
                _, c, p, n = ps
                comp_pins[(cur, c)][p] = n
                net_pins[(cur, n)].append((c, p))
    return comp_pins, net_pins


def pt_in_tri(px, py, a, b, c):
    def sign(p1, p2, p3):
        return (p1[0] - p3[0]) * (p2[1] - p3[1]) - (p2[0] - p3[0]) * (p1[1] - p3[1])

    d1 = sign((px, py), a, b)
    d2 = sign((px, py), b, c)
    d3 = sign((px, py), c, a)
    return not (((d1 < 0) or (d2 < 0) or (d3 < 0)) and ((d1 > 0) or (d2 > 0) or (d3 > 0)))


def main():
    ana_pcb_path = os.path.join(R3_DIR, "Analog", "HRG_Analog_R3.PcbDoc")
    dig_pcb_path = os.path.join(R3_DIR, "Digital", "HRG_Digital_R3.PcbDoc")

    ana_pcb = Pcb(ana_pcb_path)
    dig_pcb = Pcb(dig_pcb_path)
    r0_pcb = Pcb(R0_ANA_PCB)

    bx0, by0, bx1, by1 = ana_pcb.bbox()
    dx0, dy0, dx1, dy1 = dig_pcb.bbox()
    r0x0, r0y0, _, _ = r0_pcb.bbox()

    ana_vals = extract_sch_values(os.path.join(R3_DIR, "Analog"))
    dig_vals = extract_sch_values(os.path.join(R3_DIR, "Digital"))
    comp_pins, net_pins = load_readback_pins(os.path.join(R3_DIR, "Altium_R3_回读.txt"))

    # 1. Copper / routing check
    ana_ole = OleFile(ana_pcb_path)
    dig_ole = OleFile(dig_pcb_path)
    ana_tracks = collections.Counter(t["layer_name"] for t in prims_mod.tracks(ana_pcb_path))
    dig_tracks = collections.Counter(t["layer_name"] for t in prims_mod.tracks(dig_pcb_path))

    # 2. Placeholder component values
    placeholder_caps = sorted([k for k, v in ana_vals.items() if v["comment"] == "_F"])
    placeholder_res = sorted([k for k, v in ana_vals.items() if v["comment"] == "_R"])
    dnp_matrix = sorted([k for k, v in ana_vals.items() if k.startswith("R4") and "DNP" in v["comment"]])
    cv_cap_dielectric = {k: ana_vals[k]["params"].get("材质", "") for k in placeholder_caps}

    # 3. Decoupling cap distances
    comp_xy_r3 = {
        c["designator"]: ((c["x"] - bx0) * 0.0254, (c["y"] - by0) * 0.0254, c["pattern"], c["layer"])
        for c in ana_pcb.components
    }
    comp_xy_r0 = {
        c["designator"]: ((c["x"] - r0x0) * 0.0254, (c["y"] - r0y0) * 0.0254, c["pattern"], c["layer"])
        for c in r0_pcb.components
    }

    def is_ic(c):
        return c in ("A1", "A201", "X1", "X201") or c.startswith("U")

    decap_metrics = []
    for (proj, c), mp in sorted(comp_pins.items()):
        if proj != "Analog" or not c.startswith("C") or len(mp) != 2:
            continue
        nets = list(mp.values())
        gnds = [n for n in nets if n in ("AGND", "DGND")]
        sigs = [n for n in nets if n not in ("AGND", "DGND")]
        if not gnds or not sigs:
            continue
        snet = sigs[0]
        ics = [ic for ic, _ in net_pins[("Analog", snet)] if is_ic(ic)]
        if not ics:
            continue
        cx, cy, _, _ = comp_xy_r3[c]
        best = None
        for ic in set(ics):
            ix, iy, pat, _ = comp_xy_r3[ic]
            dc = math.hypot(ix - cx, iy - cy)
            pkg_r = 8.5 if "STAMP" in pat else (2.5 if ("SOP8" in pat or "SOT-223" in pat or "OSC" in pat) else 1.5)
            de = max(0.0, dc - pkg_r)
            dr0 = None
            if c in comp_xy_r0 and ic in comp_xy_r0:
                x0, y0, _, _ = comp_xy_r0[c]
                ix0, iy0, _, _ = comp_xy_r0[ic]
                dr0 = round(max(0.0, math.hypot(ix0 - x0, iy0 - y0) - pkg_r), 2)
            cand = (round(de, 2), round(dc, 2), dr0, ic)
            if best is None or cand[0] < best[0]:
                best = cand
        decap_metrics.append(
            {
                "cap": c,
                "value": ana_vals.get(c, {}).get("comment", ""),
                "net": snet,
                "nearest_ic": best[3],
                "r3_pkg_edge_dist_mm": best[0],
                "r3_center_dist_mm": best[1],
                "gat_r0_pkg_edge_dist_mm": best[2],
            }
        )
    decap_metrics.sort(key=lambda d: d["r3_pkg_edge_dist_mm"], reverse=True)

    # 4. Ratsnest crossing over HEAD1
    apads = decode_all_pads(ana_pcb_path)
    by_net = collections.defaultdict(list)
    for p in apads:
        if p["net"]:
            by_net[p["net"]].append(((p["x"] - bx0) * 0.0254, (p["y"] - by0) * 0.0254, p["comp"], p["num"]))

    crossing_nets = []
    for net, pts in sorted(by_net.items()):
        if net in ("AGND", "DGND"):
            continue
        xs = [pt[0] for pt in pts]
        if min(xs) < 10.0 and max(xs) > 48.0:
            crossing_nets.append(
                {
                    "net": net,
                    "span_x_mm": round(max(xs) - min(xs), 2),
                    "x_min_mm": round(min(xs), 2),
                    "x_max_mm": round(max(xs), 2),
                    "endpoints": [f"{pt[2]}.{pt[3]}" for pt in pts],
                }
            )
    crossing_nets.sort(key=lambda x: x["span_x_mm"], reverse=True)

    # 5. Head triangle & bolt circle intrusion
    tri = [(20.977, 27.075), (64.977, 27.075), (42.977, 65.075)]
    xc, yc, r_bcd = 42.977, 39.7066, 25.3684
    in_tri = []
    in_bcd = []
    for c in ana_pcb.components:
        cx, cy = (c["x"] - bx0) * 0.0254, (c["y"] - by0) * 0.0254
        if pt_in_tri(cx, cy, *tri):
            in_tri.append(c["designator"])
        if math.hypot(cx - xc, cy - yc) <= r_bcd:
            in_bcd.append(c["designator"])

    summary = {
        "target_project": R3_DIR,
        "analog_board": {
            "outline_mm": [round((bx1 - bx0) * 0.0254, 4), round((by1 - by0) * 0.0254, 4)],
            "component_count": len(ana_pcb.components),
            "top_components": sum(1 for c in ana_pcb.components if c["layer"] == "TOP"),
            "bottom_components": sum(1 for c in ana_pcb.components if c["layer"] != "TOP"),
            "signal_copper_tracks": sum(v for k, v in ana_tracks.items() if k in ("TOP", "BOTTOM")),
            "vias_bytes": ana_ole.paths.get("Vias6/Data", {}).get("size", 0),
            "polygons_bytes": ana_ole.paths.get("Polygons6/Data", {}).get("size", 0),
            "fiducial_count": sum(1 for c in ana_pcb.components if "FID" in c["designator"].upper() or "MARK" in c["designator"].upper()),
            "stackup": extract_stackup(ana_pcb_path),
            "placeholder_cv_caps_F": placeholder_caps,
            "cv_cap_dielectric_param": cv_cap_dielectric,
            "placeholder_resistors_R": placeholder_res,
            "dnp_head_matrix_links": dnp_matrix,
            "decap_total": len(decap_metrics),
            "decap_gt_5mm_count": sum(1 for d in decap_metrics if d["r3_pkg_edge_dist_mm"] > 5.0),
            "decap_gt_10mm_count": sum(1 for d in decap_metrics if d["r3_pkg_edge_dist_mm"] > 10.0),
            "top_15_worst_decaps": decap_metrics[:15],
            "digital_ratsnest_crossing_head_count": len(crossing_nets),
            "top_15_crossing_nets": crossing_nets[:15],
            "components_in_3pillar_triangle_count": len(in_tri),
            "components_in_3pillar_triangle": in_tri,
            "components_in_50p7mm_bolt_circle_count": len(in_bcd),
        },
        "digital_board": {
            "outline_mm": [round((dx1 - dx0) * 0.0254, 4), round((dy1 - dy0) * 0.0254, 4)],
            "component_count": len(dig_pcb.components),
            "top_components": sum(1 for c in dig_pcb.components if c["layer"] == "TOP"),
            "bottom_components": sum(1 for c in dig_pcb.components if c["layer"] != "TOP"),
            "signal_copper_tracks": sum(v for k, v in dig_tracks.items() if k in ("TOP", "BOTTOM")),
            "vias_bytes": dig_ole.paths.get("Vias6/Data", {}).get("size", 0),
            "polygons_bytes": dig_ole.paths.get("Polygons6/Data", {}).get("size", 0),
            "fiducial_count": sum(1 for c in dig_pcb.components if "FID" in c["designator"].upper() or "MARK" in c["designator"].upper()),
            "stackup": extract_stackup(dig_pcb_path),
        },
    }

    with open(OUT_JSON, "w", encoding="utf-8", newline="\n") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)
    print(f"Wrote {OUT_JSON} ({os.path.getsize(OUT_JSON)} bytes)")


if __name__ == "__main__":
    main()
