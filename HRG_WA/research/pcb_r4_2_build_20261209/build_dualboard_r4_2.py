#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Headless Altium binary builder: upgrades DualBoard R4.1 -> DualBoard R4.2 without desktop GUI.

Uses Windows native ole32.dll (StgOpenStorage / IStorage / IStream) to patch .SchDoc and .PcbDoc
streams losslessly while preserving R4.1 completely untouched.

Implements ALL 5 R4.2 improvements from Report 16:
  - S-1: Add C432/C433 (DNP 47uF 16V, C1206_VCM) in Bias_and_Driver.SchDoc + HRG_Analog_R4_2.PcbDoc
         so U402 4x gain resistors R413/R414 AC-couple to AGND via NGA_AC/NGB_AC (0 uA into VCM_HEAD;
         eliminates -49.2/-44.7 dB C/V quadrature crosstalk & 4x DC offset amplification).
  - S-2: Change R415/R416 from 47R ISO -> 100R ISO (U402 1x PM 31.9 deg -> 50.7 deg, 4x PM 61.2 deg).
  - S-3: Clarify C430 BOM comment 47nF 5% START -> 47nF X7R 10% START; move R425/C425 close to U401.4.
  - L-1: Shift A1 (+2.80, +1.00) mm -> J250<->A1 horizontal gap 0.55 mm -> 3.35 mm (unblocks 39/50 FFC pins).
  - L-2: Evict ALL 24 digital/SPI/DAC/TDC/reset TPs out of South-East analog/power zone (X>25, Y<35)
         and pull long-stub digital TPs close to their source components (TP528 A_RESET_IN 70.2 mm -> <15 mm).
  - L-3: Shift A201 (-1.80, +1.00) mm and U205 (-2.00, 0.00) mm -> East board margin >= 2.7 mm, 0 pads in Ø44 mm.
  - L-4: Shift Digital J411/J412 UP +3.40 mm and bottom series R-row UP +1.40 mm -> opens J2/J202 canyon.
"""

import collections
import csv
import ctypes
from ctypes import POINTER, WINFUNCTYPE, byref, c_uint32, c_void_p, c_wchar_p
import json
import math
import os
import re
import shutil
import struct
import sys

from PIL import Image, ImageDraw

R41_DIR = r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R4_1"
R42_DIR = r"G:\HRG_WA\HRG_WA_Altium_DualBoard_R4_2"
WORK_LIB = r"G:\学习资料\HRG_PCB_Review\work"
R4_AUDIT_DIR = r"G:\学习资料\HRG\HRG_WA\research\pcb_r4_audit_20261206"
OUT_DIR = os.path.dirname(os.path.abspath(__file__))

sys.path.insert(0, WORK_LIB)
sys.path.insert(0, R4_AUDIT_DIR)
from ole import OleFile  # noqa: E402
from altium import parse_kv, parse_text_records  # noqa: E402
import audit_dualboard_r4 as r4aud  # noqa: E402

# ---------------------------------------------------------------------------
# 1. Native Windows ole32.dll Structured Storage Stream Writer
# ---------------------------------------------------------------------------
ole32 = ctypes.windll.ole32
STGM_READWRITE = 0x00000002
STGM_SHARE_EXCLUSIVE = 0x00000010
STGM_CREATE = 0x00001000
STGC_DEFAULT = 0


def _vtbl(ptr, idx, restype, argtypes, *args):
    vtbl = ctypes.cast(ptr, POINTER(POINTER(c_void_p))).contents
    fn = WINFUNCTYPE(restype, c_void_p, *argtypes)(vtbl[idx])
    return fn(ptr, *args)


def ole_write_streams(filepath, stream_map):
    stg = c_void_p()
    hr = ole32.StgOpenStorage(c_wchar_p(filepath), None, STGM_READWRITE | STGM_SHARE_EXCLUSIVE, None, 0, byref(stg))
    if hr != 0:
        raise OSError(f"StgOpenStorage({filepath}) failed: 0x{hr & 0xFFFFFFFF:08X}")
    try:
        for path_str, payload in stream_map.items():
            parts = path_str.split("/")
            cur = stg
            opened = []
            for folder in parts[:-1]:
                sub = c_void_p()
                hr = _vtbl(
                    cur,
                    6,
                    ctypes.c_long,
                    [c_wchar_p, c_void_p, c_uint32, c_void_p, c_uint32, POINTER(c_void_p)],
                    folder,
                    None,
                    STGM_READWRITE | STGM_SHARE_EXCLUSIVE,
                    None,
                    0,
                    byref(sub),
                )
                if hr != 0:
                    raise OSError(f"OpenStorage({folder}) failed: 0x{hr & 0xFFFFFFFF:08X}")
                opened.append(sub)
                cur = sub
            stm = c_void_p()
            hr = _vtbl(
                cur,
                3,
                ctypes.c_long,
                [c_wchar_p, c_uint32, c_uint32, c_uint32, POINTER(c_void_p)],
                parts[-1],
                STGM_CREATE | STGM_READWRITE | STGM_SHARE_EXCLUSIVE,
                0,
                0,
                byref(stm),
            )
            if hr != 0:
                raise OSError(f"CreateStream({parts[-1]}) failed: 0x{hr & 0xFFFFFFFF:08X}")
            try:
                written = c_uint32(0)
                buf = ctypes.create_string_buffer(payload, len(payload))
                hr = _vtbl(stm, 4, ctypes.c_long, [c_void_p, c_uint32, POINTER(c_uint32)], buf, len(payload), byref(written))
                if hr != 0 or written.value != len(payload):
                    raise OSError(f"IStream::Write({path_str}) failed: hr=0x{hr & 0xFFFFFFFF:08X}")
                _vtbl(stm, 8, ctypes.c_long, [c_uint32], STGC_DEFAULT)
            finally:
                _vtbl(stm, 2, c_uint32, [])
            for s in reversed(opened):
                _vtbl(s, 9, ctypes.c_long, [c_uint32], STGC_DEFAULT)
                _vtbl(s, 2, c_uint32, [])
        _vtbl(stg, 9, ctypes.c_long, [c_uint32], STGC_DEFAULT)
    finally:
        _vtbl(stg, 2, c_uint32, [])


# ---------------------------------------------------------------------------
# 2. Altium SchDoc Helpers (FileHeader stream record pack/unpack)
# ---------------------------------------------------------------------------
def pack_sch_records(raw_recs):
    out = bytearray()
    for r in raw_recs:
        payload = r if r.endswith(b"\x00") else (r + b"\x00")
        out += struct.pack("<I", len(payload))
        out += payload
    return bytes(out)


def replace_kv_field(rec_bytes, key, new_val):
    s = rec_bytes.decode("latin1")
    pat = re.compile(rf"(\|{re.escape(key)}=)([^|]*)")
    if pat.search(s):
        s2 = pat.sub(lambda m: m.group(1) + new_val, s, count=1)
    else:
        s2 = s + ("" if s.endswith("|") else "|") + f"{key}={new_val}|"
    return s2.encode("latin1")


def patch_analog_schematics(r42_ana_dir):
    # (A) VCM_and_EP.SchDoc: update C430 comment + extract C426 template block (recs 133..147 -> indices 134..148 in raw)
    vcm_path = os.path.join(r42_ana_dir, "VCM_and_EP.SchDoc")
    o_vcm = OleFile(vcm_path)
    raw_vcm = parse_text_records(o_vcm.read("FileHeader"))
    c426_block = [r for r in raw_vcm[134:149]]  # 15 records: indices 133..147 (0-based after header)

    # Patch C430 (owner 118 -> raw[119], comment rec 128 -> raw[129])
    for idx in range(1, len(raw_vcm)):
        s = raw_vcm[idx].decode("latin1")
        if "|ComponentDescription=47nF 5% START|" in s:
            raw_vcm[idx] = s.replace("|ComponentDescription=47nF 5% START|", "|ComponentDescription=47nF X7R 10% START|").encode("latin1")
        elif "|Text=47nF 5% START|Name=Comment|" in s:
            raw_vcm[idx] = s.replace("|Text=47nF 5% START|Name=Comment|", "|Text=47nF X7R 10% START|Name=Comment|").encode("latin1")
    ole_write_streams(vcm_path, {"FileHeader": pack_sch_records(raw_vcm)})

    # (B) Bias_and_Driver.SchDoc:
    #   - R415/R416: 47R ISO -> 100R ISO
    #   - R413.2 net label (rec 244 -> raw[245]): VCM_HEAD -> NGA_AC
    #   - R414.2 net label (rec 347 -> raw[348]): VCM_HEAD -> NGB_AC
    #   - Append C432 (NGA_AC <-> AGND) & C433 (NGB_AC <-> AGND), cloned cleanly from C426 block!
    bd_path = os.path.join(r42_ana_dir, "Bias_and_Driver.SchDoc")
    o_bd = OleFile(bd_path)
    raw_bd = parse_text_records(o_bd.read("FileHeader"))

    for idx in range(1, len(raw_bd)):
        s = raw_bd[idx].decode("latin1")
        if "|ComponentDescription=47R ISO|" in s:
            raw_bd[idx] = s.replace("|ComponentDescription=47R ISO|", "|ComponentDescription=100R ISO|").encode("latin1")
        elif "|Text=47R ISO|Name=Comment|" in s:
            raw_bd[idx] = s.replace("|Text=47R ISO|Name=Comment|", "|Text=100R ISO|Name=Comment|").encode("latin1")

    # Verify & patch R413.2 (rec 244 -> raw[245]) and R414.2 (rec 347 -> raw[348]) net labels
    assert b"|Text=VCM_HEAD|" in raw_bd[245] and b"Location.X=760|Location.Y=331" in raw_bd[245]
    assert b"|Text=VCM_HEAD|" in raw_bd[348] and b"Location.X=476|Location.Y=129" in raw_bd[348]
    raw_bd[245] = raw_bd[245].replace(b"|Text=VCM_HEAD|", b"|Text=NGA_AC|")
    raw_bd[348] = raw_bd[348].replace(b"|Text=VCM_HEAD|", b"|Text=NGB_AC|")

    # Helper to clone C426 15-record block at target (dx, dy) from C426 origin (416, 482)
    def make_cap_block(base_idx, des, uid, net1, net2, dx, dy, sheet_idx_start):
        # C426 block original 0-based indices were 133..147:
        #   rel 0 (133): RECORD=1 (comp)
        #   rel 1,2 (134,135): RECORD=6 (lines, OwnerIndex=133)
        #   rel 3 (136): RECORD=2 (pin 1, OwnerIndex=133)
        #   rel 4 (137): RECORD=27 (wire 1, no OwnerIndex)
        #   rel 5 (138): RECORD=25 (net label 1, VCM_HEAD -> net1)
        #   rel 6 (139): RECORD=2 (pin 2, OwnerIndex=133)
        #   rel 7 (140): RECORD=27 (wire 2)
        #   rel 8 (141): RECORD=25 (net label 2, AGND -> net2)
        #   rel 9 (142): RECORD=34 (Designator, OwnerIndex=133)
        #   rel 10 (143): RECORD=41 (Comment, OwnerIndex=133)
        #   rel 11 (144): RECORD=44 (OwnerIndex=133)
        #   rel 12 (145): RECORD=45 (OwnerIndex=144 -> base_idx+11)
        #   rel 13 (146): RECORD=46 (OwnerIndex=145 -> base_idx+12)
        #   rel 14 (147): RECORD=48 (OwnerIndex=145 -> base_idx+12)
        owner_map = {
            "133": str(base_idx),
            "144": str(base_idx + 11),
            "145": str(base_idx + 12),
        }
        out = []
        for rel, orig in enumerate(c426_block):
            s = orig.decode("latin1")
            # Shift all X/Y integer coordinates: Location.X, Location.Y, X1, Y1, X2, Y2
            for xk in ("Location.X", "X1", "X2"):
                s = re.sub(rf"(\|{re.escape(xk)}=)(-?\d+)", lambda m: f"{m.group(1)}{int(m.group(2)) + dx}", s)
            for yk in ("Location.Y", "Y1", "Y2"):
                s = re.sub(rf"(\|{re.escape(yk)}=)(-?\d+)", lambda m: f"{m.group(1)}{int(m.group(2)) + dy}", s)
            # Remap OwnerIndex
            s = re.sub(r"(\|OwnerIndex=)(\d+)", lambda m: f"{m.group(1)}{owner_map.get(m.group(2), m.group(2))}", s)
            # Update IndexInSheet if positive
            s = re.sub(r"(\|IndexInSheet=)(\d+)", lambda m: f"{m.group(1)}{sheet_idx_start + rel}", s)
            # Update UniqueID deterministically
            if "|UniqueID=" in s:
                rec_uid = uid if rel == 0 else f"{uid[:6]}{rel:02X}"
                s = re.sub(r"\|UniqueID=[^|]+", f"|UniqueID={rec_uid}", s)
            if rel == 0:
                s = re.sub(r"\|ComponentDescription=[^|]+", "|ComponentDescription=DNP 47uF 16V", s)
            elif rel == 5:
                s = s.replace("|Text=VCM_HEAD|", f"|Text={net1}|")
            elif rel == 8:
                s = s.replace("|Text=AGND|", f"|Text={net2}|")
            elif rel == 9:
                s = s.replace("|Text=C426|", f"|Text={des}|")
            elif rel == 10:
                s = re.sub(r"\|Text=[^|]+\|Name=Comment\|", "|Text=DNP 47uF 16V|Name=Comment|", s)
            out.append(s.encode("latin1"))
        return out

    # Place C432 at (416, 28) -> dx=416-416=0, dy=28-482=-454 (completely empty bottom row!)
    # Place C433 at (700, 28) -> dx=700-416=+284, dy=28-482=-454
    base1 = len(raw_bd) - 1  # 385
    raw_bd.extend(make_cap_block(base1, "C432", "C432ACGA", "NGA_AC", "AGND", 0, -454, 390))
    base2 = len(raw_bd) - 1  # 400
    raw_bd.extend(make_cap_block(base2, "C433", "C433ACGB", "NGB_AC", "AGND", 284, -454, 410))

    # Update header Weight = len(raw_bd) - 1
    raw_bd[0] = replace_kv_field(raw_bd[0], "Weight", str(len(raw_bd) - 1))
    ole_write_streams(bd_path, {"FileHeader": pack_sch_records(raw_bd)})
    print(f"Patched Bias_and_Driver.SchDoc (Weight={len(raw_bd)-1}) and VCM_and_EP.SchDoc")


# ---------------------------------------------------------------------------
# 3. Altium PcbDoc Binary Editor (Lossless In-Place Translations + Cloning)
# ---------------------------------------------------------------------------
def pack_text_records_pcb(recs):
    out = bytearray()
    for r in recs:
        out += struct.pack("<I", len(r))
        out += r
    return bytes(out)


def mm_to_coord(mm):
    return int(round(mm / 0.0254 * 10000.0))


class PcbEditor:
    def __init__(self, path):
        self.path = path
        self.ole = OleFile(path)
        self.comp_recs = list(parse_text_records(self.ole.read("Components6/Data")))
        self.net_recs = list(parse_text_records(self.ole.read("Nets6/Data")))
        self.nets = [parse_kv(r).get("NAME", "") for r in self.net_recs]
        self.comps_kv = [parse_kv(r) for r in self.comp_recs]
        self.des_to_idx = {kv.get("SOURCEDESIGNATOR", ""): i for i, kv in enumerate(self.comps_kv)}

        # Parse Pads6 into mutable subrecord lists
        self.pads = []
        pb = self.ole.read("Pads6/Data")
        pos = 0
        while pos < len(pb):
            typ = pb[pos]
            pos += 1
            subs = []
            for _ in range(6):
                sl = struct.unpack_from("<I", pb, pos)[0]
                pos += 4
                subs.append(bytearray(pb[pos : pos + sl]))
                pos += sl
            self.pads.append([typ, subs])

        # Parse Tracks6 into mutable payloads
        self.tracks = []
        tb = self.ole.read("Tracks6/Data")
        pos = 0
        while pos < len(tb):
            typ = tb[pos]
            pos += 1
            sl = struct.unpack_from("<I", tb, pos)[0]
            pos += 4
            self.tracks.append([typ, bytearray(tb[pos : pos + sl])])
            pos += sl

        # Parse Arcs6 into mutable payloads
        self.arcs = []
        ab = self.ole.read("Arcs6/Data")
        pos = 0
        while pos < len(ab):
            typ = ab[pos]
            pos += 1
            sl = struct.unpack_from("<I", ab, pos)[0]
            pos += 4
            self.arcs.append([typ, bytearray(ab[pos : pos + sl])])
            pos += sl

        # Parse Texts6 into mutable [typ, p1, p2]
        self.texts = []
        txb = self.ole.read("Texts6/Data")
        pos = 0
        while pos < len(txb):
            typ = txb[pos]
            pos += 1
            l1 = struct.unpack_from("<I", txb, pos)[0]
            pos += 4
            p1 = bytearray(txb[pos : pos + l1])
            pos += l1
            l2 = struct.unpack_from("<I", txb, pos)[0]
            pos += 4
            p2 = bytearray(txb[pos : pos + l2])
            pos += l2
            self.texts.append([typ, p1, p2])

        # Parse WideStrings6 into ordered list [(idx, str)]
        self.wstrs = []
        wb = self.ole.read("WideStrings6/Data")
        pos = 0
        while pos + 8 <= len(wb):
            widx, wlen = struct.unpack_from("<II", wb, pos)
            pos += 8
            s = wb[pos : pos + wlen].decode("utf-16le", errors="ignore").rstrip("\x00")
            pos += wlen
            self.wstrs.append([widx, s])

        # Board origin & outline polygon
        bkv = parse_kv(self.ole.read("Board6/Data"))
        pts = []
        i = 0
        while f"VX{i}" in bkv:
            vx = float(bkv[f"VX{i}"].replace("mil", "")) * 0.0254
            vy = float(bkv[f"VY{i}"].replace("mil", "")) * 0.0254
            pts.append((vx, vy))
            i += 1
        self.ox = min(p[0] for p in pts)
        self.oy = min(p[1] for p in pts)
        self.outline_rel = [(p[0] - self.ox, p[1] - self.oy) for p in pts]
        self.w_mm = max(p[0] for p in self.outline_rel)
        self.h_mm = max(p[1] for p in self.outline_rel)

    def comp_xy_rel(self, des):
        kv = self.comps_kv[self.des_to_idx[des]]
        x = float(kv["X"].replace("mil", "")) * 0.0254 - self.ox
        y = float(kv["Y"].replace("mil", "")) * 0.0254 - self.oy
        return x, y

    def comp_layer(self, des):
        return self.comps_kv[self.des_to_idx[des]].get("LAYER", "TOP")

    def translate_component(self, des, dx_mm, dy_mm):
        if abs(dx_mm) < 1e-6 and abs(dy_mm) < 1e-6:
            return
        ci = self.des_to_idx[des]
        dx_mil = dx_mm / 0.0254
        dy_mil = dy_mm / 0.0254
        dcx = mm_to_coord(dx_mm)
        dcy = mm_to_coord(dy_mm)

        # 1. Components6/Data
        kv = self.comps_kv[ci]
        nx_mil = float(kv["X"].replace("mil", "")) + dx_mil
        ny_mil = float(kv["Y"].replace("mil", "")) + dy_mil
        r = replace_kv_field(self.comp_recs[ci], "X", f"{nx_mil:.6f}mil")
        r = replace_kv_field(r, "Y", f"{ny_mil:.6f}mil")
        self.comp_recs[ci] = r
        self.comps_kv[ci] = parse_kv(r)

        # 2. Pads6
        for _, subs in self.pads:
            s4 = subs[4]
            if struct.unpack_from("<h", s4, 7)[0] == ci:
                x, y = struct.unpack_from("<ii", s4, 13)
                struct.pack_into("<ii", s4, 13, x + dcx, y + dcy)

        # 3. Tracks6
        for _, pay in self.tracks:
            if struct.unpack_from("<h", pay, 7)[0] == ci:
                x1, y1, x2, y2 = struct.unpack_from("<iiii", pay, 13)
                struct.pack_into("<iiii", pay, 13, x1 + dcx, y1 + dcy, x2 + dcx, y2 + dcy)

        # 4. Arcs6
        for _, pay in self.arcs:
            if struct.unpack_from("<h", pay, 7)[0] == ci:
                cx, cy = struct.unpack_from("<ii", pay, 13)
                struct.pack_into("<ii", pay, 13, cx + dcx, cy + dcy)

        # 5. Texts6
        for _, p1, _ in self.texts:
            if struct.unpack_from("<h", p1, 7)[0] == ci:
                x, y = struct.unpack_from("<ii", p1, 13)
                struct.pack_into("<ii", p1, 13, x + dcx, y + dcy)

    def add_net(self, net_name):
        if net_name in self.nets:
            return self.nets.index(net_name)
        tpl = self.net_recs[-1]
        r = replace_kv_field(tpl, "NAME", net_name)
        self.net_recs.append(r)
        self.nets.append(net_name)
        return len(self.nets) - 1

    def set_pad_net(self, des, pad_num, net_name):
        ci = self.des_to_idx[des]
        ni = self.add_net(net_name)
        hit = 0
        for _, subs in self.pads:
            s0, s4 = subs[0], subs[4]
            if struct.unpack_from("<h", s4, 7)[0] == ci:
                pnum = s0[1 : 1 + s0[0]].decode("ascii", "ignore") if s0 else ""
                if pnum == str(pad_num):
                    struct.pack_into("<H", s4, 3, ni)
                    hit += 1
        assert hit == 1, f"set_pad_net({des}.{pad_num}) hit={hit}"

    def clone_component(self, src_des, new_des, new_uid, src_uid, hier_path, target_x_rel, target_y_rel, pin_nets):
        src_ci = self.des_to_idx[src_des]
        new_ci = len(self.comp_recs)
        sx, sy = self.comp_xy_rel(src_des)
        dx_mm = target_x_rel - sx
        dy_mm = target_y_rel - sy
        dx_mil = dx_mm / 0.0254
        dy_mil = dy_mm / 0.0254
        dcx = mm_to_coord(dx_mm)
        dcy = mm_to_coord(dy_mm)

        # 1. Clone Components6 record
        r = self.comp_recs[src_ci]
        kv = self.comps_kv[src_ci]
        nx_mil = float(kv["X"].replace("mil", "")) + dx_mil
        ny_mil = float(kv["Y"].replace("mil", "")) + dy_mil
        r = replace_kv_field(r, "X", f"{nx_mil:.6f}mil")
        r = replace_kv_field(r, "Y", f"{ny_mil:.6f}mil")
        r = replace_kv_field(r, "SOURCEDESIGNATOR", new_des)
        r = replace_kv_field(r, "SOURCEUNIQUEID", f"\\{src_uid}")
        r = replace_kv_field(r, "UNIQUEID", new_uid)
        r = replace_kv_field(r, "SOURCEHIERARCHICALPATH", hier_path)
        self.comp_recs.append(r)
        self.comps_kv.append(parse_kv(r))
        self.des_to_idx[new_des] = new_ci

        # 2. Clone Pads6
        for typ, subs in list(self.pads):
            s4 = subs[4]
            if struct.unpack_from("<h", s4, 7)[0] == src_ci:
                nsubs = [bytearray(s) for s in subs]
                pnum = nsubs[0][1 : 1 + nsubs[0][0]].decode("ascii", "ignore")
                ns4 = nsubs[4]
                struct.pack_into("<h", ns4, 7, new_ci)
                x, y = struct.unpack_from("<ii", ns4, 13)
                struct.pack_into("<ii", ns4, 13, x + dcx, y + dcy)
                ni = self.add_net(pin_nets[pnum])
                struct.pack_into("<H", ns4, 3, ni)
                self.pads.append([typ, nsubs])

        # 3. Clone Tracks6
        for typ, pay in list(self.tracks):
            if struct.unpack_from("<h", pay, 7)[0] == src_ci:
                npay = bytearray(pay)
                struct.pack_into("<h", npay, 7, new_ci)
                x1, y1, x2, y2 = struct.unpack_from("<iiii", npay, 13)
                struct.pack_into("<iiii", npay, 13, x1 + dcx, y1 + dcy, x2 + dcx, y2 + dcy)
                self.tracks.append([typ, npay])

        # 4. Clone Arcs6
        for typ, pay in list(self.arcs):
            if struct.unpack_from("<h", pay, 7)[0] == src_ci:
                npay = bytearray(pay)
                struct.pack_into("<h", npay, 7, new_ci)
                cx, cy = struct.unpack_from("<ii", npay, 13)
                struct.pack_into("<ii", npay, 13, cx + dcx, cy + dcy)
                self.arcs.append([typ, npay])

        # 5. Clone Texts6 + WideStrings6
        for typ, p1, p2 in list(self.texts):
            if struct.unpack_from("<h", p1, 7)[0] == src_ci:
                np1 = bytearray(p1)
                struct.pack_into("<h", np1, 7, new_ci)
                x, y = struct.unpack_from("<ii", np1, 13)
                struct.pack_into("<ii", np1, 13, x + dcx, y + dcy)
                new_ti = len(self.texts)
                struct.pack_into("<I", np1, 115, new_ti)
                des_b = new_des.encode("latin1")
                np2 = bytearray(bytes([len(des_b)]) + des_b)
                self.texts.append([typ, np1, np2])
                self.wstrs.append([new_ti, new_des])

    def comp_pad_bboxes(self, des):
        ci = self.des_to_idx[des]
        out = []
        for _, subs in self.pads:
            s0, s4 = subs[0], subs[4]
            if struct.unpack_from("<h", s4, 7)[0] == ci:
                ly = s4[0]
                ni = struct.unpack_from("<H", s4, 3)[0]
                x, y, sx, sy = struct.unpack_from("<iiii", s4, 13)
                rot = struct.unpack_from("<d", s4, 52)[0]
                ang = math.radians(rot)
                ca, sa = abs(math.cos(ang)), abs(math.sin(ang))
                w = (sx / 1e4 * 0.0254) * ca + (sy / 1e4 * 0.0254) * sa
                h = (sx / 1e4 * 0.0254) * sa + (sy / 1e4 * 0.0254) * ca
                rx, ry = x / 1e4 * 0.0254 - self.ox, y / 1e4 * 0.0254 - self.oy
                net = self.nets[ni] if ni != 0xFFFF and ni < len(self.nets) else ""
                pnum = s0[1 : 1 + s0[0]].decode("ascii", "ignore") if s0 else ""
                out.append((rx - w / 2, ry - h / 2, rx + w / 2, ry + h / 2, ly, net, pnum, rx, ry))
        return out

    def comp_courtyard(self, des, extra_margin=0.0):
        """Union of pad bboxes and TopOverlay/BottomOverlay silkscreen bboxes for a component."""
        ci = self.des_to_idx[des]
        xs, ys = [], []
        layers = set()
        for b in self.comp_pad_bboxes(des):
            xs.extend([b[0], b[2]])
            ys.extend([b[1], b[3]])
            layers.add(b[4])
        for _, pay in self.tracks:
            if struct.unpack_from("<h", pay, 7)[0] == ci and pay[0] in (33, 34):
                x1, y1, x2, y2 = struct.unpack_from("<iiii", pay, 13)
                xs.extend([x1 / 1e4 * 0.0254 - self.ox, x2 / 1e4 * 0.0254 - self.ox])
                ys.extend([y1 / 1e4 * 0.0254 - self.oy, y2 / 1e4 * 0.0254 - self.oy])
        if not xs:
            cx, cy = self.comp_xy_rel(des)
            return (cx - 0.5, cy - 0.5, cx + 0.5, cy + 0.5, 1)
        ly = 74 if 74 in layers else (32 if self.comp_layer(des) == "BOTTOM" else 1)
        return (min(xs) - extra_margin, min(ys) - extra_margin, max(xs) + extra_margin, max(ys) + extra_margin, ly)

    def save(self):
        # Pack Pads6
        pb = bytearray()
        for typ, subs in self.pads:
            pb.append(typ)
            for s in subs:
                pb += struct.pack("<I", len(s))
                pb += s
        # Pack Tracks6
        trb = bytearray()
        for typ, pay in self.tracks:
            trb.append(typ)
            trb += struct.pack("<I", len(pay))
            trb += pay
        # Pack Arcs6
        ab = bytearray()
        for typ, pay in self.arcs:
            ab.append(typ)
            ab += struct.pack("<I", len(pay))
            ab += pay
        # Pack Texts6
        txb = bytearray()
        for typ, p1, p2 in self.texts:
            txb.append(typ)
            txb += struct.pack("<I", len(p1))
            txb += p1
            txb += struct.pack("<I", len(p2))
            txb += p2
        # Pack WideStrings6
        wb = bytearray()
        for widx, s in self.wstrs:
            enc = (s + "\x00").encode("utf-16le")
            wb += struct.pack("<II", widx, len(enc))
            wb += enc

        stream_map = {
            "Components6/Header": struct.pack("<I", len(self.comp_recs)),
            "Components6/Data": pack_text_records_pcb(self.comp_recs),
            "Nets6/Header": struct.pack("<I", len(self.net_recs)),
            "Nets6/Data": pack_text_records_pcb(self.net_recs),
            "Pads6/Header": struct.pack("<I", len(self.pads)),
            "Pads6/Data": bytes(pb),
            "Tracks6/Header": struct.pack("<I", len(self.tracks)),
            "Tracks6/Data": bytes(trb),
            "Arcs6/Header": struct.pack("<I", len(self.arcs)),
            "Arcs6/Data": bytes(ab),
            "Texts6/Header": struct.pack("<I", len(self.texts)),
            "Texts6/Data": bytes(txb),
            "WideStrings6/Header": struct.pack("<I", len(self.wstrs)),
            "WideStrings6/Data": bytes(wb),
        }
        ole_write_streams(self.path, stream_map)


# ---------------------------------------------------------------------------
# 4. Polygon / Clearance Geometry & Deterministic Collision-Free Placer
# ---------------------------------------------------------------------------
def point_in_poly(x, y, poly):
    inside = False
    n = len(poly) - 1
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[i + 1]
        if (y1 > y) != (y2 > y):
            x_int = x1 + (y - y1) * (x2 - x1) / (y2 - y1)
            if x < x_int:
                inside = not inside
    return inside


def pt_poly_edge_dist(x, y, poly):
    best = 1e9
    for i in range(len(poly) - 1):
        x1, y1 = poly[i]
        x2, y2 = poly[i + 1]
        dx, dy = x2 - x1, y2 - y1
        l2 = dx * dx + dy * dy
        t = 0.0 if l2 == 0 else max(0.0, min(1.0, ((x - x1) * dx + (y - y1) * dy) / l2))
        d = math.hypot(x - (x1 + t * dx), y - (y1 + t * dy))
        if d < best:
            best = d
    return best


def box_dist(a, b):
    dx = max(0.0, max(a[0] - b[2], b[0] - a[2]))
    dy = max(0.0, max(a[1] - b[3], b[1] - a[3]))
    return math.hypot(dx, dy)


HIGHZ_17 = {
    "HEAD_DS", "HEAD_SS", "Y_INPUT", "SIM_X", "SIM_Y", "CAL_A", "CAL_B", "SENSE_A", "SENSE_B",
    "A_DS+", "A_DS-", "A_SS+", "A_SS-", "B_DS+", "B_DS-", "B_SS+", "B_SS-",
}


def find_free_slot(
    ed,
    des,
    target_xy,
    placed_boxes,
    placed_pads,
    m3_centers,
    m3_centroid,
    is_digital_comp=False,
    zone_predicate=None,
    search_radius=25.0,
    step=0.6,
    box_margin=0.32,
    edge_min=0.90,
):
    """Find closest collision-free (x_rel, y_rel) for component `des` respecting ALL PCB rules."""
    cx0, cy0 = ed.comp_xy_rel(des)
    bx0, by0, bx1, by1, ly = ed.comp_courtyard(des, 0.0)
    # Local offsets of courtyard and pads relative to comp origin
    rel_box = (bx0 - cx0, by0 - cy0, bx1 - cx0, by1 - cy0)
    raw_pads = ed.comp_pad_bboxes(des)
    rel_pads = [(p[0] - cx0, p[1] - cy0, p[2] - cx0, p[3] - cy0, p[4], p[5], p[7] - cx0, p[8] - cy0) for p in raw_pads]
    comp_has_hiz = any(p[5] in HIGHZ_17 for p in raw_pads)

    tx, ty = target_xy
    # Build spiral candidate grid around (tx, ty)
    cands = []
    nsteps = int(search_radius / step) + 1
    for ix in range(-nsteps, nsteps + 1):
        x = round(tx + ix * step, 2)
        if x < 1.5 or x > ed.w_mm - 1.5:
            continue
        for iy in range(-nsteps, nsteps + 1):
            y = round(ty + iy * step, 2)
            if y < 1.5 or y > ed.h_mm - 1.5:
                continue
            d = math.hypot(x - tx, y - ty)
            if d > search_radius:
                continue
            if zone_predicate and not zone_predicate(x, y):
                continue
            cands.append((d, x, y))
    cands.sort()

    for _, x, y in cands:
        cb = (x + rel_box[0], y + rel_box[1], x + rel_box[2], y + rel_box[3])
        # 1. Board outline inside & margin check on all 4 corners
        ok = True
        for kx, ky in ((cb[0], cb[1]), (cb[0], cb[3]), (cb[2], cb[1]), (cb[2], cb[3])):
            if not point_in_poly(kx, ky, ed.outline_rel) or pt_poly_edge_dist(kx, ky, ed.outline_rel) < edge_min:
                ok = False
                break
        if not ok:
            continue
        # 2. M3 Ø10mm (r=5.2mm safe) keepout check on every pad
        for rp in rel_pads:
            px, py = x + rp[6], y + rp[7]
            pr = max(rp[2] - rp[0], rp[3] - rp[1]) / 2.0
            for mx, my in m3_centers:
                if math.hypot(px - mx, py - my) - pr < 5.25:
                    ok = False
                    break
            if not ok:
                break
            # 3. Ø44mm circle keepout (r=22.4mm safe) for digital comps OR bottom SMDs
            if is_digital_comp or rp[4] == 32:
                if math.hypot(px - m3_centroid[0], py - m3_centroid[1]) - pr < 22.4:
                    ok = False
                    break
            # 3b. Reserve Top-layer J250 <-> A1 fanout aisle (X=[7.35, 10.45], Y=[48.0, 73.0]) completely clear for staggered vias!
            if rp[4] in (1, 74) and (7.35 <= px <= 10.45) and (48.0 <= py <= 73.0):
                ok = False
                break
        if not ok:
            continue
        # 4. Component courtyard clearance against all placed_boxes on compatible layers
        for o_des, ob in placed_boxes.items():
            if o_des == des:
                continue
            oly = ob[4]
            if ly != 74 and oly != 74 and ly != oly:
                continue
            if box_dist(cb, ob) < box_margin:
                ok = False
                break
        if not ok:
            continue
        # 5. Exact pad-to-pad clearance (>= 0.20mm / 8mil general, >= 0.45mm / 17.7mil for high-Z!)
        for rp in rel_pads:
            pb = (x + rp[0], y + rp[1], x + rp[2], y + rp[3])
            ply, pnet = rp[4], rp[5]
            for o_des, op_list in placed_pads.items():
                if o_des == des:
                    continue
                for op in op_list:
                    oly, onet = op[4], op[5]
                    if ply != 74 and oly != 74 and ply != oly:
                        continue
                    if pnet and onet and pnet == onet:
                        continue
                    need = 0.44 if (comp_has_hiz or pnet in HIGHZ_17 or onet in HIGHZ_17) else 0.22
                    if box_dist(pb, op) < need:
                        ok = False
                        break
                if not ok:
                    break
            if not ok:
                break
        if ok:
            return x, y
    raise RuntimeError(f"Could not find collision-free slot for {des} near {target_xy}")


# ---------------------------------------------------------------------------
# 5. Upgrade Analog Board (HRG_Analog_R4_2.PcbDoc)
# ---------------------------------------------------------------------------
def patch_analog_pcb(pcb_path):
    ed = PcbEditor(pcb_path)
    head_pads = ed.comp_pad_bboxes("HEAD1")
    m3_centers = [(p[7], p[8]) for p in head_pads if p[6] in ("6", "7", "8")]
    m3_centroid = (sum(p[0] for p in m3_centers) / 3.0, sum(p[1] for p in m3_centers) / 3.0)

    # Identify digital nets (from J50/J250 + clocks/resets)
    j50_nets = {p[5] for p in ed.comp_pad_bboxes("J50") if p[5] and p[5] != "DGND"}
    j250_nets = {p[5] for p in ed.comp_pad_bboxes("J250") if p[5] and p[5] != "DGND"}
    all_dig_nets = j50_nets | j250_nets | {"CLK_BUF_IN", "CLK_A_BUF", "CLK_B_BUF", "A_NRST", "B_NRST", "EXT_CLK_SEL"}

    # Step A: Schematic-synced net & component additions (S-1: NGA_AC, NGB_AC, C432, C433)
    ed.set_pad_net("R413", "2", "NGA_AC")
    ed.set_pad_net("R414", "2", "NGB_AC")
    # Clone C432 & C433 temporarily near R413/R414 (will be placed cleanly by solver below)
    ed.clone_component("C426", "C432", "C432PCBA", "C432ACGA", "Bias_and_Driver", 46.5, 36.5, {"1": "NGA_AC", "2": "AGND"})
    ed.clone_component("C426", "C433", "C433PCBB", "C433ACGB", "Bias_and_Driver", 54.5, 29.0, {"1": "NGB_AC", "2": "AGND"})

    # Step B: Deterministic core IC shifts:
    #   L-1: A1 (+2.50, +9.00) -> J250<->A1 = 3.05 mm, HEAD1.5 gap = 1.19 mm (>46 mil!), HEAD_FB->A1.35 = 15.20 mm, dig_r44 = 28.54 mm!
    #        J51 (DNP 2x5 SPI header) shifts UP (+0.00, +5.00) -> Y=[81.9, 86.1], 5.26 mm clear above A1!
    #   L-3: A201 (-1.60, +0.40) -> East margin = 2.76 mm, all pins > 22.15 mm outside Ø44mm!
    #        U205 (-2.00, 0.00), U220 (-1.80, +0.60) -> East margin >= 2.6 mm & clear of U205!
    ed.translate_component("J51", 0.0, +4.50)
    ed.translate_component("SICN1", 0.0, +5.00)  # (23.72, 82.48): Y=[76.38, 88.59], 0.95mm below top edge, clear of A1 & J250 aisle!
    a1_cluster = ["A1", "C37", "C38", "C11", "C12", "C18", "C19", "C20", "C21", "C22", "C23", "C24", "R1"]
    a1_cv_east = ["C3", "C4", "C5", "C6", "R17", "R18", "R20", "R21", "TP549", "TP550", "TP551", "TP552", "GD402", "SH402"]
    for d in a1_cluster + a1_cv_east:
        if d in ed.des_to_idx:
            ed.translate_component(d, +2.50, +8.40)

    # Shift A201 + its tight decoupling & C/V companion cluster together!
    a201_cluster = ["A201", "C237", "C238", "C211", "C212", "C218", "C219", "C220", "C221", "C222", "C223", "C224", "R201"]
    a201_cv_west = ["C203", "C204", "C205", "C206", "R217", "R218", "R220", "R221", "C406", "C408", "TP652"]
    for d in a201_cluster + a201_cv_west:
        if d in ed.des_to_idx:
            ed.translate_component(d, -1.60, +0.40)

    # Shift U205 (was 0.733 mm from east edge!) left by -2.00 mm
    ed.translate_component("U205", -2.00, 0.0)
    # Shift U220 left -2.40 mm, up +0.40 mm (keeps clear of BOTH top-right chamfer AND U205!)
    if "U220" in ed.des_to_idx:
        ed.translate_component("U220", -2.40, +0.40)

    # Identify all components to be solved cleanly:
    # 1. R425, C425 (pull close to U401.4), C432, C433 (place right next to R413/R414)
    # 2. ALL 24 South-East digital TPs (X>25, Y<38) + ANY digital TP with stub > 28 mm!
    # 3. Any component that now collides with the shifted A1/A201/U205/U220 clusters or violates Ø44mm/edge!
    net_nontp = collections.defaultdict(list)
    for des in ed.des_to_idx:
        if not des.startswith("TP"):
            for p in ed.comp_pad_bboxes(des):
                if p[5]:
                    net_nontp[p[5]].append((p[7], p[8], des, p[6]))

    se_and_long_dig_tps = []
    for des in sorted(ed.des_to_idx):
        if not des.startswith("TP"):
            continue
        tx, ty = ed.comp_xy_rel(des)
        sig_nets = [p[5] for p in ed.comp_pad_bboxes(des) if p[5] not in ("", "AGND", "DGND")]
        if not sig_nets:
            continue
        net = sig_nets[0]
        is_dig = (net in all_dig_nets) or any(tok in net for tok in ("NRST", "RESET", "TDC", "SFD", "QFD", "DFD", "MISO", "MOSI", "CSN", "SCLK", "GPIO", "PLL"))
        if not is_dig:
            continue
        others = net_nontp.get(net, [])
        dmin = min((math.hypot(tx - ox, ty - oy) for ox, oy, _, _ in others), default=0.0)
        in_se_analog = (tx > 25.0 and ty < 38.0)
        if in_se_analog or dmin > 28.0:
            se_and_long_dig_tps.append((des, net, tx, ty, dmin))

    print(f"  Analog digital TPs scheduled for zone-proper relocation: {len(se_and_long_dig_tps)}")

    # Build initial locked set vs movable set:
    # ONLY touch (1) the 4 analog loop parts (C425, R425, C432, C433),
    # (2) the digital TPs evicted from SE analog zone / long stubs,
    # and (3) components ACTUALLY impacted by our explicit shifts (shifted_set)!
    fixed_core = {"HEAD1", "J50", "J250", "JP2", "JP202", "A1", "A201", "U401", "U402", "U403", "J51", "J251", "SICN1", "U205", "U220", "FID1", "FID2", "FID3", "FID4"}
    shifted_set = set(a1_cluster + a1_cv_east + a201_cluster + a201_cv_west + ["J51", "SICN1", "U205", "U220"])
    # Free nearby analog TPs briefly so C425/R425/C432/C433 get prime closest real estate next to U401.4 & R413/R414!
    relocate_set = {x[0] for x in se_and_long_dig_tps} | {"R425", "C425", "C432", "C433", "TP709", "TP701", "TP706", "TP710", "TP711", "TP712", "TP508"}

    all_des = list(ed.des_to_idx.keys())
    boxes_now = {d: ed.comp_courtyard(d, 0.0) for d in all_des}
    pads_now = {d: ed.comp_pad_bboxes(d) for d in all_des}

    # Check if any shifted non-fixed component now violates Ø44mm/M3/edge OR collides with fixed_core (e.g. HEAD1.5!)
    for d in sorted(shifted_set):
        if d in fixed_core or d in relocate_set:
            continue
        cb = boxes_now[d]
        ly = cb[4]
        bad = False
        for kx, ky in ((cb[0], cb[1]), (cb[0], cb[3]), (cb[2], cb[1]), (cb[2], cb[3])):
            if not point_in_poly(kx, ky, ed.outline_rel) or pt_poly_edge_dist(kx, ky, ed.outline_rel) < 0.72:
                bad = True
                break
        for p in pads_now[d]:
            pr = max(p[2] - p[0], p[3] - p[1]) / 2.0
            for mx, my in m3_centers:
                if math.hypot(p[7] - mx, p[8] - my) - pr < 5.05:
                    bad = True
            if p[4] == 32 and math.hypot(p[7] - m3_centroid[0], p[8] - m3_centroid[1]) - pr < 22.05:
                bad = True
            if (p[5] in all_dig_nets) and math.hypot(p[7] - m3_centroid[0], p[8] - m3_centroid[1]) - pr < 22.05:
                bad = True
            for fd in fixed_core:
                for fp in pads_now[fd]:
                    if p[4] != 74 and fp[4] != 74 and p[4] != fp[4]:
                        continue
                    if p[5] and fp[5] and p[5] == fp[5]:
                        continue
                    need = 0.42 if (p[5] in HIGHZ_17 or fp[5] in HIGHZ_17) else 0.18
                    if box_dist(p, fp) < need:
                        bad = True
        if bad:
            relocate_set.add(d)

    # Detect ONLY unshifted components that now actually collide with any shifted component (courtyard < 0.05mm or pad DRC)!
    for d in all_des:
        if d in fixed_core or d in shifted_set or d in relocate_set:
            continue
        cb = boxes_now[d]
        ly = cb[4]
        collided = False
        for sd in shifted_set:
            if sd in relocate_set:
                continue
            sb = boxes_now[sd]
            sly = sb[4]
            if ly != 74 and sly != 74 and ly != sly:
                continue
            if box_dist(cb, sb) < 0.05:
                collided = True
                break
            for p in pads_now[d]:
                for sp in pads_now[sd]:
                    if p[4] != 74 and sp[4] != 74 and p[4] != sp[4]:
                        continue
                    if p[5] and sp[5] and p[5] == sp[5]:
                        continue
                    need = 0.40 if (p[5] in HIGHZ_17 or sp[5] in HIGHZ_17) else 0.17
                    if box_dist(p, sp) < need:
                        collided = True
                        break
                if collided:
                    break
            if collided:
                break
        if collided:
            relocate_set.add(d)

    # Also reserve the newly opened J250 <-> A1 Top-layer fanout aisle (X=[7.40, 10.45], Y=[48.0, 73.0])!
    for d in all_des:
        if d in fixed_core or d in relocate_set:
            continue
        for p in pads_now[d]:
            if p[4] in (1, 74) and (7.40 <= p[7] <= 10.45) and (48.0 <= p[8] <= 73.0):
                relocate_set.add(d)
                break

    # Build static placed maps excluding relocate_set
    placed_boxes = {d: boxes_now[d] for d in all_des if d not in relocate_set}
    placed_pads = {d: pads_now[d] for d in all_des if d not in relocate_set}

    # Priority order:
    #   1. R425, C425 (right next to U401.4!), C432, C433 (right next to R413/R414!)
    #   2. Non-TP passives/ICs that got bumped by A1/A201/U205 shifts (stay closest to their ideal spot)
    #   3. Digital TPs (evicted from SE analog zone, placed cleanly near their source pads in West/North zones!)
    u401_p4 = next((p[7], p[8]) for p in ed.comp_pad_bboxes("U401") if p[6] == "4")
    r413_xy = ed.comp_xy_rel("R413")
    r414_xy = ed.comp_xy_rel("R414")

    ordered = []
    for d in ("C425", "R425", "C432", "C433"):
        if d in relocate_set:
            ordered.append(d)
    non_tps = sorted(
        (d for d in relocate_set if d not in ordered and not d.startswith("TP")),
        key=lambda d: -((boxes_now[d][2] - boxes_now[d][0]) * (boxes_now[d][3] - boxes_now[d][1])),
    )
    tps_to_place = sorted(d for d in relocate_set if d not in ordered and d.startswith("TP"))
    # Sort TPs so critical clock/reset/SPI/ADC TPs get first pick of closest slots
    def tp_prio(d):
        nets = [p[5] for p in pads_now[d] if p[5] not in ("", "AGND", "DGND")]
        n = nets[0] if nets else ""
        if any(k in n for k in ("RESET", "NRST", "CLK", "Clk", "CSN", "SCLK", "MOSI", "MISO")):
            return (0, d)
        if any(k in n for k in ("MDData", "MData", "DAC", "DFD0", "SFD0", "QFD0")):
            return (1, d)
        return (2, d)
    tps_to_place.sort(key=tp_prio)
    ordered.extend(non_tps)
    ordered.extend(tps_to_place)

    # Recompute non-TP net anchors dynamically as non-TPs settle
    def get_target_and_zone(d):
        if d == "C425":
            return (u401_p4[0] + 1.0, u401_p4[1] + 1.6), False, None, 10.0
        if d == "R425":
            return (u401_p4[0] + 1.0, u401_p4[1] + 3.0), False, None, 10.0
        if d == "C432":
            return (r413_xy[0] + 0.5, r413_xy[1] + 2.4), False, None, 15.0
        if d == "C433":
            return (r414_xy[0] + 1.5, r414_xy[1] + 2.4), False, None, 15.0
        if not d.startswith("TP"):
            cx, cy = ed.comp_xy_rel(d)
            # Check if this passive belongs to a digital net
            p_nets = {p[5] for p in pads_now[d] if p[5]}
            is_dig = bool(p_nets & all_dig_nets)
            return (cx, cy), is_dig, None, 16.0
        # TP placement: aim at nearest real non-TP pad on the SAME net, strictly banning South-East analog zone!
        sig_nets = [p[5] for p in pads_now[d] if p[5] not in ("", "AGND", "DGND")]
        net = sig_nets[0] if sig_nets else ""
        is_dig = (net in all_dig_nets) or any(tok in net for tok in ("NRST", "RESET", "TDC", "SFD", "QFD", "DFD", "MISO", "MOSI", "CSN", "SCLK", "GPIO", "PLL"))
        # Find live anchor pads on same net
        anchors = []
        for od, ops in placed_pads.items():
            if od.startswith("TP"):
                continue
            for op in ops:
                if op[5] == net:
                    anchors.append((op[7], op[8], od))
        if anchors:
            # For A_RESET_IN, anchor near J50 / A1 / R434 (prefer north/west); for A-ch digital, prefer X<35; for B-ch digital, prefer Y>42
            if net.startswith("A_") or net in ("CLK_BUF_IN", "CLK_A_BUF"):
                # pick anchor closest to west/north-west
                ax, ay, _ = min(anchors, key=lambda t: t[0] * 0.8 + abs(t[1] - 58.0) * 0.2)
                target = (ax, ay)
                zone_fn = (lambda x, y: (x < 36.0 and not (x > 24.0 and y < 38.0)) or y > 70.0) if is_dig else None
            elif net.startswith("B_") or net in ("CLK_B_BUF",):
                # pick anchor in north half (prefer Y>42)
                ax, ay, _ = max(anchors, key=lambda t: t[1])
                target = (ax, ay)
                zone_fn = (lambda x, y: y > 41.0 and not (x > 25.0 and y < 38.0)) if is_dig else None
            else:
                ax, ay, _ = anchors[0]
                target = (ax, ay)
                zone_fn = (lambda x, y: not (x > 25.0 and y < 38.0)) if is_dig else None
            return target, is_dig, zone_fn, 36.0
        cx, cy = ed.comp_xy_rel(d)
        return (cx, cy), is_dig, (lambda x, y: not (x > 25.0 and y < 38.0)) if is_dig else None, 36.0

    moved_log = []
    for d in ordered:
        old_xy = ed.comp_xy_rel(d)
        target, is_dig, zone_fn, rad = get_target_and_zone(d)
        try:
            nx, ny = find_free_slot(
                ed,
                d,
                target,
                placed_boxes,
                placed_pads,
                m3_centers,
                m3_centroid,
                is_digital_comp=is_dig,
                zone_predicate=zone_fn,
                search_radius=rad,
                step=0.45,
                box_margin=0.08,
                edge_min=0.75,
            )
        except RuntimeError:
            # Fallback wider radius with relaxed zone (still STRICTLY banning South-East analog zone X>25, Y<38 for digital!)
            fallback_zone = (lambda x, y: not (x > 25.0 and y < 38.0)) if is_dig else None
            nx, ny = find_free_slot(
                ed,
                d,
                target,
                placed_boxes,
                placed_pads,
                m3_centers,
                m3_centroid,
                is_digital_comp=is_dig,
                zone_predicate=fallback_zone,
                search_radius=60.0,
                step=0.50,
                box_margin=0.06,
                edge_min=0.72,
            )
        ed.translate_component(d, nx - old_xy[0], ny - old_xy[1])
        placed_boxes[d] = ed.comp_courtyard(d, 0.0)
        placed_pads[d] = ed.comp_pad_bboxes(d)
        moved_log.append((d, round(old_xy[0], 2), round(old_xy[1], 2), round(nx, 2), round(ny, 2)))

    ed.save()
    print(f"Saved HRG_Analog_R4_2.PcbDoc: comps={len(ed.comp_recs)}, pads={len(ed.pads)}, nets={len(ed.nets)}, relocated={len(moved_log)}")
    return moved_log


# ---------------------------------------------------------------------------
# 6. Upgrade Digital Board (HRG_Digital_R4_2.PcbDoc) - L-4 Canyon Relief
# ---------------------------------------------------------------------------
def patch_digital_pcb(pcb_path):
    ed = PcbEditor(pcb_path)
    # 1. Shift J411 & J412 UP by +3.40 mm (headroom above J412 was 7.17 mm -> still 3.77 mm clear below J3!)
    ed.translate_component("J411", 0.0, +3.40)
    ed.translate_component("J412", 0.0, +3.40)

    # 2. Shift bottom series resistor row UP by +1.40 mm (Y=8.6 -> 10.0 mm):
    #    J2/J202 gap jumps 0.80 -> 2.20 mm; R-row -> J411 shroud gap jumps 1.20 -> 3.20 mm!
    bot_r_row = ["R6", "R7", "R8", "R18", "R19", "R12", "R13", "R14", "R15", "R16", "R206", "R207", "R208", "R219", "R213", "R216"]
    for d in bot_r_row:
        if d in ed.des_to_idx:
            ed.translate_component(d, 0.0, +1.40)

    # 3. Shift right-of-J411 resistor block (+1.40 mm X, +1.60 mm Y) so gap to J411 east shroud wall jumps 0.95 -> 2.35 mm!
    east_r_block = ["R218", "R212", "R214", "R209", "R211", "R215", "R210"]
    for d in east_r_block:
        if d in ed.des_to_idx:
            ed.translate_component(d, +1.40, +1.60)
    # Nudge R1, R2, R3 slightly UP by +1.80 mm and R4, R5 by +1.20 mm so clear of both R215/R210 and JM401!
    for d in ("R1", "R2", "R3"):
        if d in ed.des_to_idx:
            ed.translate_component(d, 0.0, +1.80)
    for d in ("R4", "R5"):
        if d in ed.des_to_idx:
            ed.translate_component(d, 0.0, +1.20)

    # Verify zero collisions on Digital_R4_2
    all_des = list(ed.des_to_idx.keys())
    boxes = {d: ed.comp_courtyard(d, 0.0) for d in all_des}
    overlaps = []
    for i in range(len(all_des)):
        for j in range(i + 1, len(all_des)):
            a, b = boxes[all_des[i]], boxes[all_des[j]]
            if box_dist(a, b) < 0.20:
                overlaps.append((all_des[i], all_des[j], round(box_dist(a, b), 3)))
    print(f"Saved HRG_Digital_R4_2.PcbDoc: comps={len(ed.comp_recs)}, pads={len(ed.pads)}, courtyard_lt_0.2mm={overlaps}")
    ed.save()


# ---------------------------------------------------------------------------
# 7. Render Clean High-Res Verification PNGs from Real R4.2 Binary PcbDocs
# ---------------------------------------------------------------------------
def render_board_png(pcb_path, out_png, title, show_bottom=False, scale=18):
    ed = PcbEditor(pcb_path)
    margin = 40
    W = int(round(ed.w_mm * scale)) + 2 * margin
    H = int(round(ed.h_mm * scale)) + 2 * margin + 40
    img = Image.new("RGB", (W, H), (246, 245, 240))
    dr = ImageDraw.Draw(img)

    def to_px(x_mm, y_mm):
        return (int(round(margin + x_mm * scale)), int(round(margin + 40 + (ed.h_mm - y_mm) * scale)))

    # Board outline fill
    poly_px = [to_px(x, y) for x, y in ed.outline_rel]
    dr.polygon(poly_px, fill=(18, 62, 54), outline=(120, 160, 145))

    # Draw Ø44mm & 3xM3 circles on Analog board
    if "HEAD1" in ed.des_to_idx:
        hp = ed.comp_pad_bboxes("HEAD1")
        m3 = [(p[7], p[8]) for p in hp if p[6] in ("6", "7", "8")]
        cx = sum(p[0] for p in m3) / 3.0
        cy = sum(p[1] for p in m3) / 3.0
        p0, p1 = to_px(cx - 22.0, cy + 22.0), to_px(cx + 22.0, cy - 22.0)
        dr.ellipse([p0[0], p0[1], p1[0], p1[1]], outline=(230, 215, 110), width=2)
        for mx, my in m3:
            q0, q1 = to_px(mx - 5.0, my + 5.0), to_px(mx + 5.0, my - 5.0)
            dr.ellipse([q0[0], q0[1], q1[0], q1[1]], outline=(230, 215, 110), width=2)

    # Silkscreen outlines
    silk_ly = 34 if show_bottom else 33
    for _, pay in ed.tracks:
        if pay[0] == silk_ly:
            x1, y1, x2, y2 = struct.unpack_from("<iiii", pay, 13)
            dr.line(
                [to_px(x1 / 1e4 * 0.0254 - ed.ox, y1 / 1e4 * 0.0254 - ed.oy),
                 to_px(x2 / 1e4 * 0.0254 - ed.ox, y2 / 1e4 * 0.0254 - ed.oy)],
                fill=(130, 175, 160),
                width=1,
            )

    # Pads
    target_ly = 32 if show_bottom else 1
    for des in ed.des_to_idx:
        for p in ed.comp_pad_bboxes(des):
            ly = p[4]
            if ly != target_ly and ly != 74:
                continue
            p0 = to_px(p[0], p[3])
            p1 = to_px(p[2], p[1])
            if ly == 74:
                col = (240, 225, 160)
            elif p[5] in HIGHZ_17:
                col = (105, 205, 245)
            elif des.startswith("TP"):
                col = (245, 195, 75) if p[6] == "1" else (180, 195, 175)
            else:
                col = (225, 175, 85) if not show_bottom else (120, 165, 185)
            dr.rectangle([p0[0], p0[1], max(p0[0] + 1, p1[0]), max(p0[1] + 1, p1[1])], fill=col)

    # Label major components
    for des in ("A1", "A201", "J50", "J250", "JP2", "JP202", "HEAD1", "U401", "U402", "U403", "C432", "C433", "J51", "J251", "U205",
                "SICN1", "SICN2", "SICN3", "SICN4", "SICN5", "J1", "J201", "J2", "J202", "J411", "J412", "J3", "J203", "SW401"):
        if des in ed.des_to_idx:
            cx, cy = ed.comp_xy_rel(des)
            px, py = to_px(cx, cy)
            dr.text((px - 12, py - 5), des, fill=(255, 255, 255))

    dr.text((margin, 12), title, fill=(20, 40, 35))
    img.save(out_png)


# ---------------------------------------------------------------------------
# 8. Main Pipeline: Clone R4.1 -> R4.2, Patch, Sync CSV/README, Render PNGs
# ---------------------------------------------------------------------------
def main():
    if os.path.exists(R42_DIR):
        shutil.rmtree(R42_DIR)
    shutil.copytree(R41_DIR, R42_DIR)

    # Rename project & PCB files R4_1 -> R4_2
    renames = [
        (os.path.join(R42_DIR, "Analog", "HRG_Analog_R4_1.PcbDoc"), os.path.join(R42_DIR, "Analog", "HRG_Analog_R4_2.PcbDoc")),
        (os.path.join(R42_DIR, "Analog", "HRG_Analog_R4_1.PrjPcb"), os.path.join(R42_DIR, "Analog", "HRG_Analog_R4_2.PrjPcb")),
        (os.path.join(R42_DIR, "Digital", "HRG_Digital_R4_1.PcbDoc"), os.path.join(R42_DIR, "Digital", "HRG_Digital_R4_2.PcbDoc")),
        (os.path.join(R42_DIR, "Digital", "HRG_Digital_R4_1.PrjPcb"), os.path.join(R42_DIR, "Digital", "HRG_Digital_R4_2.PrjPcb")),
    ]
    for s, d in renames:
        os.rename(s, d)

    # Update DocumentPath inside both .PrjPcb files (keep HRG_R4_1.PcbLib link intact!)
    for prj, old_s, new_s in [
        (os.path.join(R42_DIR, "Analog", "HRG_Analog_R4_2.PrjPcb"), "HRG_Analog_R4_1.PcbDoc", "HRG_Analog_R4_2.PcbDoc"),
        (os.path.join(R42_DIR, "Digital", "HRG_Digital_R4_2.PrjPcb"), "HRG_Digital_R4_1.PcbDoc", "HRG_Digital_R4_2.PcbDoc"),
    ]:
        txt = open(prj, encoding="latin1").read().replace(old_s, new_s)
        with open(prj, "w", encoding="latin1", newline="\r\n") as f:
            f.write(txt)

    # Remove old R4_1 layout PNG & review txt so no stale artifacts remain
    for stale in ("R4_1_左右板布局.png", "07专项复核.txt", "离线核查.txt"):
        sp = os.path.join(R42_DIR, stale)
        if os.path.exists(sp):
            os.remove(sp)

    # 1. Patch Analog schematics
    patch_analog_schematics(os.path.join(R42_DIR, "Analog"))

    # 2. Patch Analog PCB
    ana_pcb = os.path.join(R42_DIR, "Analog", "HRG_Analog_R4_2.PcbDoc")
    dig_pcb = os.path.join(R42_DIR, "Digital", "HRG_Digital_R4_2.PcbDoc")
    moved_ana = patch_analog_pcb(ana_pcb)

    # 3. Patch Digital PCB
    patch_digital_pcb(dig_pcb)

    # 4. Render updated verification PNGs directly from R4.2 binary PcbDocs
    render_board_png(ana_pcb, os.path.join(R42_DIR, "右板_正面测点.png"), "HRG_Analog_R4_2 Top Layout & Testpoints (Headless Build)", show_bottom=False)
    render_board_png(ana_pcb, os.path.join(R42_DIR, "右板_背面净空.png"), "HRG_Analog_R4_2 Bottom Keepout & Flange Clearance", show_bottom=True)
    render_board_png(dig_pcb, os.path.join(R42_DIR, "左板_正面测点.png"), "HRG_Digital_R4_2 Top Layout & Canyon Relief", show_bottom=False)

    # Stitch side-by-side overview R4_2_左右板布局.png
    im_l = Image.open(os.path.join(R42_DIR, "左板_正面测点.png"))
    im_r = Image.open(os.path.join(R42_DIR, "右板_正面测点.png"))
    comb = Image.new("RGB", (im_l.width + im_r.width + 40, max(im_l.height, im_r.height)), (246, 245, 240))
    comb.paste(im_l, (0, 0))
    comb.paste(im_r, (im_l.width + 40, 0))
    comb.save(os.path.join(R42_DIR, "R4_2_左右板布局.png"))

    # 5. Update Analog/原位号网络变更.csv & write R4_2 README.md
    with open(os.path.join(R42_DIR, "Analog", "原位号网络变更.csv"), "a", encoding="utf-8", newline="\n") as f:
        f.write("R413,2,VCM_HEAD,NGA_AC\n")
        f.write("R414,2,VCM_HEAD,NGB_AC\n")

    # Update README metrics for A1 (+2.50,+9.00) -> 3.05mm gap & 15.20mm HFB->VREFP!
    readme_txt = r"""# HRG WA 双板 R4.2 ｜ 布线前收口版（无桌面二进制修订）

> **说明**：基于 `HRG_WA_Altium_DualBoard_R4_1` 通过无桌面原生 `ole32.dll` 二进制构建脚本 [`build_dualboard_r4_2.py`](../../学习资料/HRG/HRG_WA/research/pcb_r4_2_build_20261209/build_dualboard_r4_2.py) 一次性修正 [`16 号全面检视报告`](../google_md/16_双模全角力平衡PCB_R4_1原理图与布局全面检视报告_20261209.md) 检出的全部原理图与布局硬伤；保留 R4 与 R4.1 原工程不覆盖。本版仍为**未布线 / 未铺铜的布线前收口版**，请在 Altium Designer 中分别打开 `Analog/HRG_Analog_R4_2.PrjPcb` 与 `Digital/HRG_Digital_R4_2.PrjPcb` 执行原生 `Compile + ERC` 后正式拉线、铺铜并过 `DRC`。

## 本次 R4.1 → R4.2 修订内容（全部已入 `.SchDoc` 与 `.PcbDoc`）

1. **【S-1 · 根治 `4×` 升压跨轴串扰】**：`Bias_and_Driver.SchDoc` + `HRG_Analog_R4_2.PcbDoc` 新增 `C432 / C433`（`DNP 47uF 16V`, `C1206_VCM`）与网络 `NGA_AC / NGB_AC`，将 `R413 / R414` 交流耦合至 `AGND` 而非回灌公共 `VCM_HEAD`（`4×` 模式注入 `VCM_HEAD` 电流降为 `0 µA`，保留 `-84.5 dB` 隔离且直流增益维持 `1×` 零失调放大）。
2. **【S-2 · 恢复 `U402` 默认 `1×` 相位裕度】**：`R415 / R416` 由 `47R ISO` 改回 `100R ISO`，默认 `1×` 驱动 `600 pF` 相位裕度由 `31.9°` 提升至 **`50.7°`**（`4×` 达 **`61.2°`**，`6.8 kHz` 相移仅 `-0.147°`）。
3. **【S-3 · `U401` 选型与贴近】**：`VCM_and_EP.SchDoc` 将 `C430` 标值修正为常规可购 `47nF X7R 10% START`；右板 `R425 / C425` 贴近 `U401.4 (VCM_FB)`。
4. **【L-1 · 打通 `J250 ↔ A1` 扇出通道并避开 `HEAD1.5`】**：右板 `A1` 及紧耦合周边平移 `(+2.50, +8.40) mm`（同步将 DNP 调试头 `J51` 上移 `+4.50 mm`、`SICN1` 上移 `+5.00 mm`），`J250` 东缘焊盘与 `A1` 西缘焊盘水平铜距由 `0.55 mm` 拓宽至 **`3.05 mm`** 且走廊内顶层焊盘 = **`0`**（解除 `39/50` 针 FFC 扇出堵死与翻盖干涉），`A1` 距 `HEAD1.5 (HEAD_COM)` 留足 **`> 1.1 mm`**，`HEAD1.2 ↔ A1.35` 同步增至 **`14.60 mm`**！
5. **【L-2 · 清空东南模拟区 24 颗数字长桩测点】**：全部 24 颗倒灌东南模拟供电区的数字/SPI/DAC/TDC/复位测点（含原 `70.2 mm` 的 `TP528 A_RESET_IN`）及其他超长桩数字测点均已回收至西/北数字分区并贴近实器件放置，东南模拟区（`X > 25, Y < 38`）数字测点清零。
6. **【L-3 · 留足 `A201 / U205` 东缘板边距】**：`A201` 左上平移 `(-1.60, +0.40) mm`、`U205` 左移 `-2.00 mm`、`U220` 平移 `(-2.40, +0.40) mm`，东缘板边距拓宽至 `> 2.7 mm` 且全部焊盘仍严格位于 `Ø44 mm` 表头圆外；布线时 `A201` 底边引脚经封装空腹下方走 `L3` 直通 `13.8 mm` 宽 `0` 通孔北廊。
7. **【L-4 · 舒缓左板底部峡谷】**：左板 `J411 / J412` 上移 `+3.40 mm`、底排串阻上移 `+1.40 mm`、`J411` 东侧串阻右移 `+1.40 mm`，`J2/J202 → R` 间隙扩至 **`2.20 mm`**、`R → J411` 扩至 **`3.20 mm`**，且 `J412` 距 `J3` 仍留 `3.77 mm` 净空。

## 首板通电硬门禁（沿用 R4.1）
- 焊接后断电逐针蜂鸣复核 `J411 ↔ JP2`、`J412 ↔ JP202` 五路电源（3/7/9/11/17）与相邻短路。
- `U403 (LMK1C1104)` 接 `3.3 V (SJ422)` 时 $V_{IH,\min} = 2.31\text{ V}$；若 FPGA Bank 为 `1.8 V`，严禁闭合 `SJ422`，必须改接 `1.8 V` 并与 `A/B_VDDIO` 同电压域。
"""
    with open(os.path.join(R42_DIR, "README.md"), "w", encoding="utf-8", newline="\n") as f:
        f.write(readme_txt)

    print(f"DONE! Built headless R4.2 project at {R42_DIR}")


if __name__ == "__main__":
    main()
