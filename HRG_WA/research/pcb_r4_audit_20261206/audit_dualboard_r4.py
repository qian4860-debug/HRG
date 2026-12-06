#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Independent deep binary CAD, stackup, netlist, schematic topology & DRC audit for DualBoard R4."""

import collections
import csv
import json
import math
import os
import re
import struct
import sys

R4_DIR = r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R4"
R3_DIR = r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R3"
WORK_LIB = r"G:\学习资料\HRG_PCB_Review\work"
OUT_DIR = os.path.dirname(os.path.abspath(__file__))
OUT_JSON = os.path.join(OUT_DIR, "r4_audit_summary.json")

sys.path.insert(0, WORK_LIB)
from ole import OleFile  # noqa: E402
from altium import parse_text_records, parse_kv, num, mil  # noqa: E402
from pcb import Pcb  # noqa: E402
import sch  # noqa: E402
import prims as prims_mod  # noqa: E402


def decode_all_pads_v2(path):
    """Robust Pads6 decoder handling any pad string length & coordinate range."""
    o = OleFile(path)
    nets = [parse_kv(r).get("NAME", "") for r in parse_text_records(o.read("Nets6/Data"))]
    comps = [parse_kv(r).get("SOURCEDESIGNATOR", "") for r in parse_text_records(o.read("Components6/Data"))]
    b = o.read("Pads6/Data")
    out = []
    pos = 0
    n = len(b)
    # Altium Pads6 binary format: each pad record is a sequence of 6 sub-records starting with type=2
    # Sub-record 0: [type=2][u32 len][pad name string: u8 slen + bytes]
    # Sub-record 1: [u32 len][unknown]
    # Sub-record 2: [u32 len][unknown]
    # Sub-record 3: [u32 len][unknown]
    # Sub-record 4: [u32 len][main pad geometry block]
    # Sub-record 5: [u32 len][stack/paste/mask block]
    while pos + 5 < n:
        if b[pos] != 2:
            break
        pos += 1
        subs = []
        ok = True
        for _ in range(6):
            if pos + 4 > n:
                ok = False
                break
            slen = struct.unpack_from("<I", b, pos)[0]
            pos += 4
            if pos + slen > n:
                ok = False
                break
            subs.append(b[pos : pos + slen])
            pos += slen
        if not ok or len(subs) < 5:
            break
        # Sub 0: pad designator (Pascal string)
        s0 = subs[0]
        dsg_len = s0[0] if s0 else 0
        dsg = s0[1 : 1 + dsg_len].decode("ascii", "ignore")
        # Sub 4: main pad data
        s4 = subs[4]
        if len(s4) < 80:
            continue
        layer = s4[0]
        ni = struct.unpack_from("<H", s4, 3)[0]
        ci = struct.unpack_from("<H", s4, 7)[0]
        x, y, sx_top, sy_top, sx_mid, sy_mid, sx_bot, sy_bot, hole = struct.unpack_from("<iiiiiiiii", s4, 13)
        shape_top = s4[49]
        rot = struct.unpack_from("<d", s4, 52)[0] if len(s4) >= 60 else 0.0
        plated = bool(s4[60]) if len(s4) > 60 else True
        out.append(
            dict(
                num=dsg,
                layer=layer,
                net=nets[ni] if ni != 0xFFFF and ni < len(nets) else "",
                comp=comps[ci] if ci != 0xFFFF and ci < len(comps) else "",
                x_mil=x / 1e4,
                y_mil=y / 1e4,
                x_mm=x / 1e4 * 0.0254,
                y_mm=y / 1e4 * 0.0254,
                sx_mm=sx_top / 1e4 * 0.0254,
                sy_mm=sy_top / 1e4 * 0.0254,
                hole_mm=hole / 1e4 * 0.0254,
                shape=shape_top,
                rot=rot,
                plated=plated,
            )
        )
    return out


def parse_board6_stackup(ole_file):
    raw = ole_file.read("Board6/Data")
    kv = parse_kv(raw)
    # 1. Check Legacy V7 layer stack (LAYER1..LAYER32, LAYERnNEXT, LAYERnCOPTHICK, LAYERnDIELHEIGHT)
    v7_layers = []
    # Walk linked list starting from LAYER1 (Top) via NEXT
    cur = 1
    seen = set()
    v7_thick_mil = 0.0
    while cur and cur not in seen and len(seen) < 40:
        seen.add(cur)
        nm = kv.get(f"LAYER{cur}NAME", "")
        ct = mil(kv.get(f"LAYER{cur}COPTHICK")) or 0.0
        dh = mil(kv.get(f"LAYER{cur}DIELHEIGHT")) or 0.0
        dt = kv.get(f"LAYER{cur}DIELTYPE", "")
        nxt = int(kv.get(f"LAYER{cur}NEXT", "0") or "0")
        is_bottom = (nm == "Bottom Layer" or nxt == 0)
        # In Altium V7 Board6: DIELTYPE=0 is Core, DIELTYPE=2 is Prepreg (both real internal dielectrics);
        # Bottom Layer's trailing DIELHEIGHT is unused outside the board.
        used_dh = 0.0 if is_bottom else dh
        v7_layers.append(dict(id=cur, name=nm, cop_mil=round(ct, 3), diel_mil=round(dh, 3), used_diel_mil=round(used_dh, 3), diel_type=dt, next=nxt))
        v7_thick_mil += ct + used_dh
        cur = nxt if nxt != 0 else 0
        if is_bottom:
            break

    # 2. Check V8 / V9 layer stack
    v8_keys = sorted(k for k in kv if "V8_" in k or "V9_" in k or "MASTERSTACK" in k)
    v9_layers = []
    v9_core_mil = 0.0
    v9_sm_mil = 0.0
    for idx in range(0, 40):
        nm = kv.get(f"V9_STACK_LAYER{idx}_NAME")
        if nm is None:
            continue
        ct_str = kv.get(f"V9_STACK_LAYER{idx}_COPTHICK", "")
        dh_str = kv.get(f"V9_STACK_LAYER{idx}_DIELHEIGHT", "")
        ct_v = mil(ct_str) or 0.0
        dh_v = mil(dh_str) or 0.0
        lt = kv.get(f"V9_STACK_LAYER{idx}_DIELTYPE", "")
        v9_layers.append(dict(idx=idx, name=nm, cop_mil=round(ct_v, 3), diel_mil=round(dh_v, 3), diel_type=lt))
        if lt == "3":
            v9_sm_mil += dh_v
        else:
            v9_core_mil += ct_v + dh_v

    return dict(
        v7_chain_count=len(v7_layers),
        v7_layers=v7_layers,
        v7_sum_mil=round(v7_thick_mil, 3),
        v7_sum_mm=round(v7_thick_mil * 0.0254, 4),
        v8_v9_key_count=len(v8_keys),
        v9_layers=v9_layers,
        v9_core_sum_mm=round(v9_core_mil * 0.0254, 4),
        v9_total_incl_sm_mm=round((v9_core_mil + v9_sm_mil) * 0.0254, 4),
        layer_stack_style=kv.get("LAYERSTACKSTYLE", ""),
        board_thickness_kv=kv.get("BOARDTHICKNESS", ""),
    )


def parse_rules6(ole_file):
    try:
        raw = ole_file.read("Rules6/Data")
    except KeyError:
        return []
    out = []
    # Altium Rules6/Data records have a 2-byte rule-kind header before u32 length + pipe-delimited text
    pos = 0
    n = len(raw)
    while pos + 6 <= n:
        rkind_id = struct.unpack_from("<H", raw, pos)[0]
        rlen = struct.unpack_from("<I", raw, pos + 2)[0]
        if pos + 6 + rlen > n:
            break
        txt = raw[pos + 6 : pos + 6 + rlen].decode("latin1", errors="ignore")
        pos += 6 + rlen
        d = parse_kv(txt)
        out.append(
            dict(
                name=d.get("NAME", ""),
                kind=d.get("RULEKIND", ""),
                priority=d.get("PRIORITY", ""),
                enabled=d.get("ENABLED", ""),
                scope1=d.get("SCOPE1EXPRESSION", ""),
                scope2=d.get("SCOPE2EXPRESSION", ""),
                gap=d.get("GAP", ""),
                ignore_in_fp=d.get("IGNOREPADTOPADCLEARANCEINFOOTPRINT", ""),
                min_w=d.get("MINLIMIT", ""),
                pref_w=d.get("PREFEREDWIDTH", ""),
                max_w=d.get("MAXLIMIT", ""),
            )
        )
    return out


def parse_tracks_by_layer(ole_file):
    try:
        b = ole_file.read("Tracks6/Data")
    except KeyError:
        return {}
    cnt = collections.Counter()
    pos = 0
    n = len(b)
    while pos + 5 <= n:
        typ = b[pos]
        sz = struct.unpack_from("<I", b, pos + 1)[0]
        if pos + 5 + sz > n:
            break
        pay = b[pos + 5 : pos + 5 + sz]
        pos += 5 + sz
        if typ == 4 and len(pay) >= 1:
            cnt[pay[0]] += 1
    return dict(cnt)


def inspect_pcb(path, label):
    p = Pcb(path)
    o = p.ole
    bb = p.bbox()
    ox, oy = (bb[0] * 0.0254, bb[1] * 0.0254) if bb else (0, 0)
    w_mm = (bb[2] - bb[0]) * 0.0254 if bb else 0
    h_mm = (bb[3] - bb[1]) * 0.0254 if bb else 0
    streams = {nm: sz for nm, sz in o.streams}
    pads = decode_all_pads_v2(path)
    for pd in pads:
        pd["rx_mm"] = round(pd["x_mm"] - ox, 3)
        pd["ry_mm"] = round(pd["y_mm"] - oy, 3)

    tracks_by_layer = parse_tracks_by_layer(o)
    # Altium copper layers: 1..32 (Top=1, Mid1..30=2..31, Bottom=32) + Internal Planes 39..54
    copper_tracks = sum(v for k, v in tracks_by_layer.items() if (1 <= k <= 32) or (39 <= k <= 54))
    vias_sz = streams.get("Vias6/Data", 0)
    polys_sz = streams.get("Polygons6/Data", 0)
    regions_sz = streams.get("Regions6/Data", 0)
    arcs_sz = streams.get("Arcs6/Data", 0)

    stackup = parse_board6_stackup(o)
    rules = parse_rules6(o)

    top_c = [c for c in p.components if c["layer"] == "TOP"]
    bot_c = [c for c in p.components if c["layer"] == "BOTTOM"]
    fiducials = [c["designator"] for c in p.components if "FID" in c["designator"].upper() or "FID" in c["pattern"].upper()]

    # Check pad-to-pad min clearance (different nets, same layer or multi-layer=74)
    # Using exact rotated bounding box or circle for round pads
    def pad_rect(pd):
        ang = math.radians(pd["rot"])
        # For 0/90/180/270
        ca, sa = abs(math.cos(ang)), abs(math.sin(ang))
        w = pd["sx_mm"] * ca + pd["sy_mm"] * sa
        h = pd["sx_mm"] * sa + pd["sy_mm"] * ca
        return w / 2.0, h / 2.0

    # Group pads by layer compatibility
    min_clr_violations = []
    # Compare all pairs of pads on Top/Bottom/Multi
    active_pads = [pd for pd in pads if pd["layer"] in (1, 32, 74) and pd["net"]]
    for i in range(len(active_pads)):
        a = active_pads[i]
        aw, ah = pad_rect(a)
        for j in range(i + 1, len(active_pads)):
            b = active_pads[j]
            if a["net"] == b["net"]:
                continue
            if a["layer"] != 74 and b["layer"] != 74 and a["layer"] != b["layer"]:
                continue
            bw, bh = pad_rect(b)
            dx = abs(a["x_mm"] - b["x_mm"]) - (aw + bw)
            dy = abs(a["y_mm"] - b["y_mm"]) - (ah + bh)
            if dx > 0.25 or dy > 0.25:
                continue
            if dx <= 0 and dy <= 0:
                dist_mm = max(dx, dy)
            else:
                dist_mm = math.hypot(max(dx, 0.0), max(dy, 0.0))
            dist_mil = dist_mm / 0.0254
            if dist_mil < 6.0:
                min_clr_violations.append(
                    dict(
                        a=f"{a['comp']}.{a['num']}({a['net']})",
                        b=f"{b['comp']}.{b['num']}({b['net']})",
                        dist_mil=round(dist_mil, 2),
                        layers=(a["layer"], b["layer"]),
                    )
                )

    return dict(
        label=label,
        path=path,
        outline_mm=[round(w_mm, 4), round(h_mm, 4)],
        origin_mm=[round(ox, 4), round(oy, 4)],
        comp_total=len(p.components),
        comp_top=len(top_c),
        comp_bot=len(bot_c),
        net_count=len(p.nets),
        pad_count=len(pads),
        fiducials=fiducials,
        tracks_by_layer=tracks_by_layer,
        copper_tracks=copper_tracks,
        vias_bytes=vias_sz,
        polygons_bytes=polys_sz,
        regions_bytes=regions_sz,
        arcs_bytes=arcs_sz,
        stackup=stackup,
        rules=rules,
        pad_clearance_lt_6mil_count=len(min_clr_violations),
        pad_clearance_lt_6mil_sample=min_clr_violations[:30],
        _pcb=p,
        _pads=pads,
    )


def parse_all_schematics(folder):
    """Parse every .SchDoc in folder: component values, comments, params, pin->net map, ERC checks."""
    sheets = sorted(f for f in os.listdir(folder) if f.lower().endswith(".schdoc"))
    all_comps = {}
    all_pin_nets = {}
    all_net_pins = collections.defaultdict(list)
    sheet_summaries = {}
    placeholders = []
    x7r_cv = []

    for sf in sheets:
        sp = os.path.join(folder, sf)
        s = sch.Sheet(sp)
        # Map OWNERINDEX -> comp record index
        comp_by_oi = {}
        for idx, r in enumerate(s.records):
            if r.get("RECORD") == "1":
                comp_by_oi[str(idx - 1)] = dict(
                    sheet=sf,
                    lib=r.get("LIBREFERENCE", ""),
                    desc=r.get("COMPONENTDESCRIPTION", ""),
                    dsg="",
                    comment="",
                    params={},
                )
        for r in s.records:
            rt = r.get("RECORD")
            oi = r.get("OWNERINDEX", "")
            if oi not in comp_by_oi:
                continue
            if rt == "34" and r.get("NAME") == "Designator":
                comp_by_oi[oi]["dsg"] = r.get("TEXT", "")
            elif rt == "41":
                nm = r.get("NAME", "")
                tx = r.get("TEXT", "")
                comp_by_oi[oi]["params"][nm] = tx
                if nm == "Comment":
                    comp_by_oi[oi]["comment"] = tx

        pmap = s.pin_map()
        sheet_summaries[sf] = dict(comps=len(comp_by_oi), pins=len(s.pins), labels=len(s.labels), ports=len(s.ports))

        for oi, c in comp_by_oi.items():
            dsg = c["dsg"]
            val = c["params"].get("Value") or c["comment"] or ""
            mat = c["params"].get("材质") or c["params"].get("Dielectric") or ""
            if val.strip() in ("_F", "_R", "?", "TBD", ""):
                if re.match(r"^(R|C|L)\d", dsg):
                    placeholders.append(dict(sheet=sf, dsg=dsg, val=val, comment=c["comment"], params=c["params"]))
            if dsg in ("C3", "C4", "C5", "C6", "C203", "C204", "C205", "C206", "C401", "C402", "C403", "C404", "C405", "C406", "C421", "C422", "C423", "C424"):
                if "X7R" in str(c["params"]).upper() or "X5R" in str(c["params"]).upper():
                    x7r_cv.append(dict(sheet=sf, dsg=dsg, val=val, params=c["params"]))
            all_comps[dsg] = c
            if dsg in pmap:
                all_pin_nets[dsg] = pmap[dsg]
                for pin, net in pmap[dsg].items():
                    if net:
                        all_net_pins[net].append((dsg, pin, sf))

    return dict(
        sheets=sheet_summaries,
        comp_count=len(all_comps),
        comps=all_comps,
        pin_nets=all_pin_nets,
        net_pins=dict(all_net_pins),
        placeholders=placeholders,
        x7r_cv=x7r_cv,
    )


def main():
    ana_pcb_path = os.path.join(R4_DIR, "Analog", "HRG_Analog_R4.PcbDoc")
    dig_pcb_path = os.path.join(R4_DIR, "Digital", "HRG_Digital_R4.PcbDoc")

    ana = inspect_pcb(ana_pcb_path, "Analog_R4")
    dig = inspect_pcb(dig_pcb_path, "Digital_R4")
    ana_sch = parse_all_schematics(os.path.join(R4_DIR, "Analog"))
    dig_sch = parse_all_schematics(os.path.join(R4_DIR, "Digital"))

    # --- SPECIFIC DEEP ELECTRICAL & MECHANICAL CHECKS ON R4 ---
    ana_pads = ana["_pads"]
    dig_pads = dig["_pads"]
    ana_p = ana["_pcb"]
    dig_p = dig["_pcb"]
    ox_a, oy_a = ana["origin_mm"]
    ox_d, oy_d = dig["origin_mm"]

    # Map comp -> {pad: net} from PCB directly (100% ground truth on board!)
    def pcb_netmap(pads):
        mp = collections.defaultdict(dict)
        for pd in pads:
            if pd["comp"]:
                mp[pd["comp"]][pd["num"]] = pd["net"]
        return dict(mp)

    ana_pm = pcb_netmap(ana_pads)
    dig_pm = pcb_netmap(dig_pads)

    # 1. Inspect ALL new R4 circuits on Analog board (U401, U402, U403, SJ401..421, C401..424, R401..434, HEAD1, J401, J51, J251, A1, A201)
    key_ana_comps = [
        "HEAD1", "A1", "A201", "U401", "U402", "U403", "J401", "J51", "J251", "JP2", "JP202",
        "SJ401", "SJ402", "SJ403", "SJ404", "SJ405", "SJ406", "SJ407", "SJ408",
        "SJ411", "SJ412", "SJ413", "SJ420", "SJ421",
        "JP11", "JP211", "JP8", "JP208", "JP14", "JP214",
        "R401", "R402", "R403", "R404", "R405", "R406", "R407", "R408", "R409", "R410",
        "R411", "R412", "R413", "R414", "R415", "R416", "R417", "R418", "R419", "R420",
        "R421", "R422", "R423", "R424", "R430", "R431", "R432", "R433", "R434",
        "C3", "C4", "C5", "C6", "C203", "C204", "C205", "C206",
        "R17", "R18", "R20", "R21", "R217", "R218", "R220", "R221",
        "C401", "C402", "C403", "C404", "C405", "C406", "C407",
        "C408", "C409", "C410", "C411", "C412", "C413", "C414", "C415", "C416", "C417",
        "C418", "C419", "C420", "C421", "C422", "C423", "C424",
        "R2", "R6", "R202", "R206", "R11", "R15", "R49", "R50", "R211", "R215", "R249", "R250",
        "R23", "R31", "R223", "R231", "U3", "U4", "U6", "U203", "U204", "U206", "U18", "U218",
        "X1", "X201",
    ]
    ana_circuit_dump = {}
    for d in key_ana_comps:
        if d in ana_pm or d in ana_sch["comps"]:
            sc = ana_sch["comps"].get(d, {})
            pc = next((c for c in ana_p.components if c["designator"] == d), {})
            ana_circuit_dump[d] = dict(
                sheet=sc.get("sheet", ""),
                lib=sc.get("lib", ""),
                val=sc.get("params", {}).get("Value") or sc.get("comment", ""),
                dnp=sc.get("params", {}).get("DNP") or sc.get("params", {}).get("Fit") or sc.get("params", {}).get("装配") or "",
                params=sc.get("params", {}),
                layer=pc.get("layer", ""),
                pattern=pc.get("pattern", ""),
                rot=pc.get("rotation", None),
                pos_mm=[round((pc.get("x") or 0) * 0.0254 - ox_a, 2), round((pc.get("y") or 0) * 0.0254 - oy_a, 2)] if pc else None,
                pcb_pins=ana_pm.get(d, {}),
            )

    # 2. Inspect ALL key Digital board circuits (SW401, U401.., SJ401, SJ411..415, J401, J411, J412, SICN1..5, J1/201, J2/202, J3/203, JTP1/201, JM401/402, D401/402, R4xx)
    dig_circuit_dump = {}
    for c in sorted(dig_p.components, key=lambda x: x["designator"]):
        d = c["designator"]
        sc = dig_sch["comps"].get(d, {})
        dig_circuit_dump[d] = dict(
            sheet=sc.get("sheet", ""),
            lib=sc.get("lib", ""),
            val=sc.get("params", {}).get("Value") or sc.get("comment", ""),
            params=sc.get("params", {}),
            layer=c["layer"],
            pattern=c["pattern"],
            rot=c["rotation"],
            pos_mm=[round((c["x"] or 0) * 0.0254 - ox_d, 2), round((c["y"] or 0) * 0.0254 - oy_d, 2)],
            pcb_pins=dig_pm.get(d, {}),
        )

    # 3. Mechanical checks on Analog R4:
    # (a) HEAD1.6/7/8 M3 standoff clearance to A1/A201 and ALL components!
    head_pads = [pd for pd in ana_pads if pd["comp"] == "HEAD1"]
    m3_pads = [pd for pd in head_pads if pd["num"] in ("6", "7", "8")]
    m3_cx = sum(pd["rx_mm"] for pd in m3_pads) / 3.0 if len(m3_pads) == 3 else 42.98
    m3_cy = sum(pd["ry_mm"] for pd in m3_pads) / 3.0 if len(m3_pads) == 3 else 39.74

    # Check bottom components inside Ø44 mm (r < 22.0 mm) around (m3_cx, m3_cy)
    bot_in_flange = []
    for pd in ana_pads:
        if pd["layer"] == 32:  # Bottom SMD pad
            r = math.hypot(pd["rx_mm"] - m3_cx, pd["ry_mm"] - m3_cy)
            if r < 22.5:
                bot_in_flange.append(dict(comp=pd["comp"], pad=pd["num"], r_mm=round(r, 2), pos=[pd["rx_mm"], pd["ry_mm"]]))

    # Check M3 (r = 5.0 mm keepout) clearance for ALL pads except HEAD1.6/7/8
    m3_near_pads = []
    for mp in m3_pads:
        for pd in ana_pads:
            if pd["comp"] == "HEAD1":
                continue
            d_cc = math.hypot(pd["rx_mm"] - mp["rx_mm"], pd["ry_mm"] - mp["ry_mm"])
            # edge distance from M3 center
            d_edge = d_cc - max(pd["sx_mm"], pd["sy_mm"]) / 2.0
            if d_edge < 5.5:
                m3_near_pads.append(
                    dict(m3=f"HEAD1.{mp['num']}", comp=pd["comp"], pad=pd["num"], layer=pd["layer"], d_center_mm=round(d_cc, 2), d_edge_mm=round(d_edge, 2))
                )

    # Check A1 & A201 min distance to M3 centers and to HEAD1.1..5
    a1_a201_check = {}
    for cname in ("A1", "A201"):
        cpads = [pd for pd in ana_pads if pd["comp"] == cname]
        if not cpads:
            continue
        xs = [pd["rx_mm"] for pd in cpads]
        ys = [pd["ry_mm"] for pd in cpads]
        min_m3 = min(math.hypot(pd["rx_mm"] - mp["rx_mm"], pd["ry_mm"] - mp["ry_mm"]) for pd in cpads for mp in m3_pads)
        min_head5 = min(
            (math.hypot(pd["rx_mm"] - hp["rx_mm"], pd["ry_mm"] - hp["ry_mm"]), pd["num"], hp["num"], hp["net"])
            for pd in cpads
            for hp in head_pads
            if hp["num"] in ("1", "2", "3", "4", "5")
        )
        # Check where pins 1, 18, 34, 42(DS+), 50(DF+), 65(MCLK) are located to confirm orientation/not mirrored!
        pin_pos = {
            pd["num"]: [pd["rx_mm"], pd["ry_mm"], pd["net"]]
            for pd in cpads
            if pd["num"] in ("1", "18", "34", "37", "40", "42", "43", "44", "45", "50", "54", "65", "66")
        }
        a1_a201_check[cname] = dict(
            pad_bbox_mm=[round(min(xs), 2), round(min(ys), 2), round(max(xs), 2), round(max(ys), 2)],
            min_m3_center_to_pad_mm=round(min_m3, 2),
            min_m3_hex_gap_mm=round(min_m3 - 3.175 - 0.8, 2),
            nearest_head_signal_pin=dict(dist_mm=round(min_head5[0], 2), ic_pad=min_head5[1], head_pad=min_head5[2], head_net=min_head5[3]),
            key_pin_coords=pin_pos,
        )

    # 4. FFC cross-board check: Right J50/J250 vs Left J1/J201 (n <-> 51-n) AND Right source TP coverage!
    ffc_a_mismatches = []
    ffc_b_mismatches = []
    for n in range(1, 51):
        rn_a = ana_pm.get("J50", {}).get(str(n), "")
        ln_a = dig_pm.get("J1", {}).get(str(51 - n), "")
        if rn_a != ln_a:
            ffc_a_mismatches.append((n, 51 - n, rn_a, ln_a))
        rn_b = ana_pm.get("J250", {}).get(str(n), "")
        ln_b = dig_pm.get("J201", {}).get(str(51 - n), "")
        if rn_b != ln_b:
            ffc_b_mismatches.append((n, 51 - n, rn_b, ln_b))

    # Source TP coverage on Right board (all TP* components on TOP layer)
    tp_top_nets_ana = {pd["net"] for pd in ana_pads if pd["comp"].startswith("TP") and pd["layer"] == 1 and pd["net"]}
    tp_bot_ana = [c["designator"] for c in ana_p.components if c["designator"].startswith("TP") and c["layer"] == "BOTTOM"]
    j50_sigs = sorted({v for k, v in ana_pm.get("J50", {}).items() if v and v != "DGND" and k.isdigit()})
    j250_sigs = sorted({v for k, v in ana_pm.get("J250", {}).items() if v and v != "DGND" and k.isdigit()})
    missing_tp_a = [net for net in j50_sigs if net not in tp_top_nets_ana]
    missing_tp_b = [net for net in j250_sigs if net not in tp_top_nets_ana]

    # Power harness check: Left J411 <-> Right JP2, Left J412 <-> Right JP202 (pin-to-pin!)
    pwr_harness = dict(J411_vs_JP2=[], J412_vs_JP202=[])
    for n in range(1, 21):
        l1 = dig_pm.get("J411", {}).get(str(n), "")
        r1 = ana_pm.get("JP2", {}).get(str(n), "")
        pwr_harness["J411_vs_JP2"].append((n, l1, r1))
        l2 = dig_pm.get("J412", {}).get(str(n), "")
        r2 = ana_pm.get("JP202", {}).get(str(n), "")
        pwr_harness["J412_vs_JP202"].append((n, l2, r2))

    # Check if any B-channel digital component / net crosses central Ø44mm head zone on Top/Bottom
    # Count digital/clock nets whose pads span across the central head box (X: 28..58, Y: 20..60)
    b_dig_nets = [net for net in j250_sigs if net != "DGND"]
    b_net_spans = {}
    for net in b_dig_nets:
        pts = [(pd["rx_mm"], pd["ry_mm"], pd["comp"], pd["num"]) for pd in ana_pads if pd["net"] == net]
        if pts:
            xs = [t[0] for t in pts]
            ys = [t[1] for t in pts]
            # check if any pad of this digital net is inside Ø44mm head circle!
            in_head = [t for t in pts if math.hypot(t[0] - m3_cx, t[1] - m3_cy) < 22.0]
            b_net_spans[net] = dict(min_x=round(min(xs), 1), max_x=round(max(xs), 1), min_y=round(min(ys), 1), max_y=round(max(ys), 1), pads_in_head_circle=in_head)

    # Check ALL digital nets (A + B + shared clock) for any pad inside Ø44mm head circle
    all_dig_in_head = {}
    for net in sorted(set(j50_sigs + j250_sigs + ["CLK_BUF_IN", "CLK_A", "CLK_B"])):
        pts = [(pd["rx_mm"], pd["ry_mm"], pd["comp"], pd["num"]) for pd in ana_pads if pd["net"] == net]
        in_h = [t for t in pts if math.hypot(t[0] - m3_cx, t[1] - m3_cy) < 22.0]
        if in_h:
            all_dig_in_head[net] = in_h

    # 5. Deep P0/P1 Audits discovered during independent verification:
    # (a) 3D Chirality Audit of J411/J412 (DC3-ZM-2X10P) vs JP2/JP202 (DC3-WG-2X10P)
    # Scalar triple product det([notch_dir, pin_exit_dir, pin1_to_19_dir]):
    # - J411/J412 (DC3-ZM-2X10P, rot=0): notch=+Y, exit=+Z, (1->19)=+X => det = +1 (looking into socket w/ notch UP: Pin1=TOP-LEFT, Pin19=TOP-RIGHT)
    # - JP2/JP202 (DC3-WG-2X10P, rot=180): notch=+Z, exit=-Y, (1->19)=-X => det = -1 (looking into socket w/ notch UP: Pin1=TOP-RIGHT, Pin19=TOP-LEFT)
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

    j411_p = {p["num"]: p for p in dig_pads if p["comp"] == "J411"}
    jp2_p = {p["num"]: p for p in ana_pads if p["comp"] == "JP2"}
    v_j411_1_19 = unit_xy(j411_p["1"], j411_p["19"])
    v_jp2_1_19 = unit_xy(jp2_p["1"], jp2_p["19"])
    det_j411 = round(det3((0.0, 1.0, 0.0), (0.0, 0.0, 1.0), v_j411_1_19), 3)
    det_jp2 = round(det3((0.0, 0.0, 1.0), (0.0, -1.0, 0.0), v_jp2_1_19), 3)
    dc3_mirrored_collisions = []
    for k in range(1, 21):
        mir = (20 - k) if (k % 2 == 1) else (22 - k)
        l_net = dig_pm.get("J411", {}).get(str(k), "")
        r_intended = ana_pm.get("JP2", {}).get(str(k), "")
        r_actual = ana_pm.get("JP2", {}).get(str(mir), "")
        if l_net != r_actual and not (l_net == "AGND" and r_actual == "AGND"):
            dc3_mirrored_collisions.append(
                dict(j411_pin=k, j411_net=l_net, intended_jp2_pin=k, intended_jp2_net=r_intended, actual_mated_jp2_pin=mir, actual_mated_jp2_net=r_actual)
            )
    dc3_3d_chirality_audit = dict(
        j411_footprint="DC3-ZM-2X10P",
        jp2_footprint="DC3-WG-2X10P",
        j411_v1_to_19=list(v_j411_1_19),
        jp2_v1_to_19=list(v_jp2_1_19),
        det_j411=det_j411,
        det_jp2=det_jp2,
        chirality_mismatch=(det_j411 * det_jp2 < 0),
        mated_collisions_with_1to1_fc20p=dc3_mirrored_collisions,
    )

    # (b) Analog Stability Audit: U402 (OPA2192) & U401 (OPA192) VCM_HEAD
    # U402 OPA2192: GBW=10 MHz, Cin_diff+cm ~ 6.5 pF + 2 pF PCB = 8.5 pF; R411/R412 = 30 kOhm, R413/R414 = DNP (1x) or 10 kOhm (4x)
    rf_u402 = 30e3
    rg_u402_4x = 10e3
    cin_u402 = 8.5e-12
    fp_u402_1x_khz = 1.0 / (2.0 * math.pi * rf_u402 * cin_u402) / 1e3
    rpar_4x = (rf_u402 * rg_u402_4x) / (rf_u402 + rg_u402_4x)
    fp_u402_4x_khz = 1.0 / (2.0 * math.pi * rpar_4x * cin_u402) / 1e3
    # U401 OPA192 VCM_HEAD capacitive load & decoupling count
    vcm_head_pins = sorted(set(f"{p['comp']}.{p['num']}" for p in ana_pads if p["net"] == "VCM_HEAD"))
    agnd_comps = {p["comp"] for p in ana_pads if p["net"] == "AGND"}
    vcm_head_decoupling_caps = sorted(
        {p["comp"] for p in ana_pads if p["net"] == "VCM_HEAD" and p["comp"].startswith("C") and p["comp"] in agnd_comps}
    )
    f_res = 6800.0
    c_load_min_nf = 6 * 0.6  # C401..C406 = 6 x 600 pF = 3.6 nF
    i_drv_per_vpk_ua = 2.0 * math.pi * f_res * 600e-12 * 1e6  # 25.64 uA/Vpk per 600 pF electrode
    analog_stability_audit = dict(
        u402_opa2192=dict(
            gbw_mhz=10.0,
            rf_ohm=rf_u402,
            cin_total_pf=round(cin_u402 * 1e12, 2),
            feedback_pole_1x_khz=round(fp_u402_1x_khz, 1),
            feedback_pole_4x_khz=round(fp_u402_4x_khz, 1),
            comp_cap_present=False,
        ),
        u401_opa192_vcm_head=dict(
            vcm_head_pin_count=len(vcm_head_pins),
            vcm_head_pins=vcm_head_pins,
            vcm_head_to_agnd_caps=vcm_head_decoupling_caps,
            direct_cload_nf_default=round(c_load_min_nf, 2),
            opa192_datasheet_cload_limit_nf=1.0,
            drive_current_per_vpk_ua=round(i_drv_per_vpk_ua, 2),
            vcm_crosstalk_mv_per_vpk_if_r401_100ohm=round(i_drv_per_vpk_ua * 1e-6 * 100.0 * 1e3, 3),
        ),
    )

    # (c) ChargeInput_15mil rule omissions + HEAD1 clearances + RS2299 EP + Digital FPGA_VIO & SICN shifts
    ci_rule = next((r for r in ana["rules"] if r["name"] == "ChargeInput_15mil"), {})
    ci_scope = ci_rule.get("scope1", "")
    expected_highz_nets = ["HEAD_DS", "HEAD_SS", "A_DS+", "A_DS-", "A_SS+", "A_SS-", "B_DS+", "B_DS-", "B_SS+", "B_SS-", "Y_INPUT", "SIM_X", "SIM_Y", "CAL_A", "CAL_B", "SENSE_A", "SENSE_B"]
    missing_highz_in_rule = [net for net in expected_highz_nets if f"InNet('{net}')" not in ci_scope]

    # RS2299 Pad 17 check
    rs2299_floating_ep = sorted(
        f"{p['comp']}.{p['num']}" for p in ana_pads if p["comp"] in ("U3", "U4", "U6", "U203", "U204", "U206") and p["num"] == "17" and not p["net"]
    )
    # HEAD1.1..5 nearest non-HEAD pad
    head_nearest = {}
    for hp in [p for p in ana_pads if p["comp"] == "HEAD1" and p["num"] in ("1", "2", "3", "4", "5")]:
        cands = []
        for p in ana_pads:
            if p["comp"] == "HEAD1":
                continue
            d = math.hypot(p["rx_mm"] - hp["rx_mm"], p["ry_mm"] - hp["ry_mm"])
            cands.append((round(d, 2), f"{p['comp']}.{p['num']}({p['net']})", p["layer"]))
        cands.sort()
        head_nearest[f"HEAD1.{hp['num']}({hp['net']})"] = cands[:5]

    # Digital FPGA_VIO power-domain check & P1/P2 chamfer distance
    fpga_vio_pins = sorted(set(f"{p['comp']}.{p['num']}" for p in dig_pads if p["net"] == "FPGA_VIO"))
    p1_chamfer_edge_mm = round(4.06 / math.sqrt(2.0) - 2.54, 3)

    # Clean internal objects before dumping JSON
    for d in (ana, dig):
        d.pop("_pcb", None)
        d.pop("_pads", None)

    summary = dict(
        analog_pcb=ana,
        digital_pcb=dig,
        analog_sch_summary=dict(
            sheets=ana_sch["sheets"],
            comp_count=ana_sch["comp_count"],
            placeholder_rc_count=len(ana_sch["placeholders"]),
            placeholder_rc=ana_sch["placeholders"],
            x7r_cv_count=len(ana_sch["x7r_cv"]),
            x7r_cv=ana_sch["x7r_cv"],
        ),
        digital_sch_summary=dict(
            sheets=dig_sch["sheets"],
            comp_count=dig_sch["comp_count"],
            placeholder_rc_count=len(dig_sch["placeholders"]),
            placeholder_rc=dig_sch["placeholders"],
        ),
        analog_mechanical=dict(
            m3_centroid_mm=[round(m3_cx, 3), round(m3_cy, 3)],
            bottom_smd_in_44mm_flange=bot_in_flange,
            pads_within_5p5mm_of_m3_center=m3_near_pads,
            a1_a201_check=a1_a201_check,
            tp_on_bottom_count=len(tp_bot_ana),
            tp_on_bottom=tp_bot_ana,
            digital_pads_inside_44mm_head_circle=all_dig_in_head,
            head_signal_nearest_pads=head_nearest,
            rs2299_floating_ep_pads=rs2299_floating_ep,
            charge_input_15mil_missing_nets=missing_highz_in_rule,
        ),
        digital_specific_checks=dict(
            fpga_vio_pins=fpga_vio_pins,
            p1_p2_chamfer_edge_clearance_mm=p1_chamfer_edge_mm,
        ),
        dc3_3d_chirality_audit=dc3_3d_chirality_audit,
        analog_stability_audit=analog_stability_audit,
        ffc_and_source_tp=dict(
            ffc_a_mismatches=ffc_a_mismatches,
            ffc_b_mismatches=ffc_b_mismatches,
            j50_signal_count=len(j50_sigs),
            j250_signal_count=len(j250_sigs),
            missing_source_tp_a=missing_tp_a,
            missing_source_tp_b=missing_tp_b,
        ),
        power_harness=pwr_harness,
        analog_key_circuits=ana_circuit_dump,
        digital_all_circuits=dig_circuit_dump,
    )

    with open(OUT_JSON, "w", encoding="utf-8", newline="\n") as f:
        json.dump(summary, f, indent=2, ensure_ascii=False)
    print(f"Wrote {OUT_JSON}")
    print(f"Analog: comps={ana['comp_total']} (T={ana['comp_top']}, B={ana['comp_bot']}), pads={ana['pad_count']}, copper_tracks={ana['copper_tracks']}, vias={ana['vias_bytes']}B, polys={ana['polygons_bytes']}B, rules={len(ana['rules'])}, fiducials={ana['fiducials']}, clr<6mil={ana['pad_clearance_lt_6mil_count']}")
    print(f"Analog stackup: v7_chain={ana['stackup']['v7_chain_count']} ({ana['stackup']['v7_sum_mm']}mm), v9_core={ana['stackup']['v9_core_sum_mm']}mm (incl SM {ana['stackup']['v9_total_incl_sm_mm']}mm)")
    print(f"Digital: comps={dig['comp_total']} (T={dig['comp_top']}, B={dig['comp_bot']}), pads={dig['pad_count']}, copper_tracks={dig['copper_tracks']}, vias={dig['vias_bytes']}B, polys={dig['polygons_bytes']}B, rules={len(dig['rules'])}, fiducials={dig['fiducials']}, clr<6mil={dig['pad_clearance_lt_6mil_count']}")
    print(f"Digital stackup: v7_chain={dig['stackup']['v7_chain_count']} ({dig['stackup']['v7_sum_mm']}mm), v9_core={dig['stackup']['v9_core_sum_mm']}mm (incl SM {dig['stackup']['v9_total_incl_sm_mm']}mm)")
    print(f"Placeholders: Ana={len(ana_sch['placeholders'])}, Dig={len(dig_sch['placeholders'])}, X7R_CV={len(ana_sch['x7r_cv'])}")
    print(f"FFC mismatches: A={len(ffc_a_mismatches)}, B={len(ffc_b_mismatches)}; Missing source TP: A={len(missing_tp_a)}, B={len(missing_tp_b)}")
    print(f"Bot SMD in Ø44mm flange: {len(bot_in_flange)}, Pads within 5.5mm of M3: {len(m3_near_pads)}, Dig nets w/ pads inside Ø44mm: {len(all_dig_in_head)}")
    print(f"DC3 3D chirality: det(J411)={det_j411}, det(JP2)={det_jp2}, mismatch={dc3_3d_chirality_audit['chirality_mismatch']}, collided_pins={len(dc3_mirrored_collisions)}")
    print(f"U402 fp(1x)={analog_stability_audit['u402_opa2192']['feedback_pole_1x_khz']} kHz, fp(4x)={analog_stability_audit['u402_opa2192']['feedback_pole_4x_khz']} kHz; U401 VCM_HEAD Cload={c_load_min_nf:.1f} nF, decaps={len(vcm_head_decoupling_caps)}")
    print(f"ChargeInput_15mil missing high-Z nets ({len(missing_highz_in_rule)}): {missing_highz_in_rule}")
    print(f"RS2299 floating EP pads ({len(rs2299_floating_ep)}): {rs2299_floating_ep}")


if __name__ == "__main__":
    main()
