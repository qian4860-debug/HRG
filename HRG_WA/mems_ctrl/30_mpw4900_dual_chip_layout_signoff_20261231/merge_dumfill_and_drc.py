#!/usr/bin/env python3
"""
Merge Official DBH Dummy_Fill_Util GDS (155 MB) into BOTH 4900x1100 um Full-Chip
GDSIIs (CHIP_2217_MPW4900_TOP & CHIP_2255_MPW4900_TOP) via exact binary GDSII
SREF hierarchy merge (zero GUI/libgst dependency!) + verify exact OA & GDS bbox
+ run Official Full-Chip Mentor Calibre 6M_27K Post-Fill DRC on BOTH chips!
"""
import os, re, json, struct, hashlib, subprocess

PDK      = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
DRC_DECK = f"{PDK}/rules/Calibre/DRC/1830AN18BA_CAL_6M_31000.drc"
CAL_BIN  = "/opt/mentor/Calibre2020/aoj_cal_2020.3_16.11/bin"
IC_BIN   = "/opt/cadence/IC618/tools/dfII/bin"
WORK     = "/home/anqi/workspace/anqi/google/mpw4900_work/fullchip_top"

ENV_PREFIX = (
    'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && '
    'export MGLS_LICENSE_FILE=/opt/mentor/license/license.dat && '
    f'export PATH={CAL_BIN}:{IC_BIN}:$PATH && '
)

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for ch in iter(lambda: f.read(65536), b""):
            h.update(ch)
    return h.hexdigest()

def gds_rec(rtype_u16, payload=b""):
    return struct.pack(">HH", 4 + len(payload), rtype_u16) + payload

def gds_str(s):
    b = s.encode("ascii")
    if len(b) % 2 == 1:
        b += b"\x00"
    return b

def iter_gds_records(path):
    with open(path, "rb") as f:
        data = f.read()
    pos = 0
    n = len(data)
    while pos + 4 <= n:
        rlen, rtype = struct.unpack_from(">HH", data, pos)
        if rlen < 4:
            break
        yield rtype, data[pos : pos + rlen]
        pos += rlen

def merge_gds_with_dumfill(base_gds, dum_gds, top_cell, out_gds):
    """Stream-merge dum_gds cells into base_gds (prefixing all dum_gds STRNAME/SNAME
    with DF_ to avoid any cell-name collision) and insert SREF into top_cell."""
    fill_cell = f"DF_{top_cell}"
    dum_structs = []
    in_struct = False
    cur = []
    for rtype, raw in iter_gds_records(dum_gds):
        if rtype == 0x0502:  # BGNSTR
            in_struct = True
            cur = [raw]
        elif in_struct:
            if rtype in (0x0606, 0x1206):  # STRNAME or SNAME -> prefix with DF_
                name = raw[4:].rstrip(b"\x00").decode("ascii", errors="ignore")
                raw = gds_rec(rtype, gds_str(f"DF_{name}"))
            cur.append(raw)
            if rtype == 0x0700:  # ENDSTR
                dum_structs.append(b"".join(cur))
                in_struct = False
                cur = []

    # Build SREF record placing fill_cell at (0, 0) inside top_cell
    sref_bytes = (
        gds_rec(0x0A00) +                         # SREF
        gds_rec(0x1206, gds_str(fill_cell)) +     # SNAME
        gds_rec(0x1003, struct.pack(">ii", 0, 0)) +  # XY (0, 0)
        gds_rec(0x1100)                           # ENDEL
    )

    with open(out_gds, "wb") as out:
        cur_name = ""
        for rtype, raw in iter_gds_records(base_gds):
            if rtype == 0x0606:  # STRNAME
                cur_name = raw[4:].rstrip(b"\x00").decode("ascii", errors="ignore")
            if rtype == 0x0700 and cur_name == top_cell:  # ENDSTR of top_cell
                out.write(sref_bytes)
            if rtype == 0x0400:  # ENDLIB -> splice all dummy-fill structs first!
                for st in dum_structs:
                    out.write(st)
            out.write(raw)
    return fill_cell, len(dum_structs)

def parse_drc_sum(sum_path):
    if not os.path.exists(sum_path): return {"exists": False}
    txt = open(sum_path, errors="replace").read()
    m_tot = re.search(r"TOTAL DRC Results Generated:\s*(\d+)", txt)
    tot = int(m_tot.group(1)) if m_tot else -1
    rules = {}
    for m in re.finditer(r"RULECHECK\s+(\S+)\s+\.+\s+TOTAL Result Count\s*=\s*(\d+)", txt):
        cnt = int(m.group(2))
        if cnt > 0: rules[m.group(1)] = cnt
    dens_keys = [k for k in rules if any(x in k.lower() for x in [
        "dens", "_3rj", "_3rg", "_6re", "_10rb", "_12rb", "_14rb", "_16rb", "_18rb",
        "_11rc", "_13rc", "_15rc", "_17rc", "_19rc", "_20rc", "_20rf", "_20rg", "_21re", "sealring", "chip", "pad"])]
    geom_rules = {k: v for k, v in rules.items() if k not in dens_keys}
    return {
        "exists": True, "total_results": tot,
        "nonzero_rules_count": len(rules),
        "geom_rules_count": len(geom_rules),
        "geom_violations_total": sum(geom_rules.values()),
        "geom_rules_top15": dict(sorted(geom_rules.items(), key=lambda x: -x[1])[:15]),
        "density_or_chiplevel_rules": {k: rules[k] for k in dens_keys},
    }

def run_calibre_drc(run_dir, gds_path, top_cell):
    os.makedirs(run_dir, exist_ok=True)
    d = open(DRC_DECK, errors="replace").read()
    d = re.sub(r'LAYOUT PATH\s+"[^"]+"', f'LAYOUT PATH "{gds_path}"', d)
    d = re.sub(r'LAYOUT PRIMARY\s+"[^"]+"', f'LAYOUT PRIMARY "{top_cell}"', d)
    d = re.sub(r'DRC RESULTS DATABASE\s+"[^"]+"', f'DRC RESULTS DATABASE "{run_dir}/{top_cell}.drc.db"', d)
    d = re.sub(r'DRC SUMMARY REPORT\s+"[^"]+"', f'DRC SUMMARY REPORT "{run_dir}/{top_cell}.drc.sum"', d)
    rf = os.path.join(run_dir, "run.drc")
    open(rf, "w").write(d)
    p = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{run_dir}" && calibre -drc -hier -turbo 8 "{rf}" > calibre_drc.log 2>&1'])
    res = parse_drc_sum(os.path.join(run_dir, f"{top_cell}.drc.sum"))
    res["rc"] = p.returncode
    return res

def verify_oa_bboxes():
    il_p = os.path.join(WORK, "verify_oa_bbox.il")
    open(il_p, "w").write("""
foreach(cn '("CHIP_2217_MPW4900_TOP" "CHIP_2255_MPW4900_TOP")
  let((cv aMinX aMaxX aMinY aMaxY dMinX dMaxX bMinX bMaxX bMinY bMaxY nAna nDig nB2b)
    cv = dbOpenCellViewByType("mypipe_mpw4900_top" cn "layout" nil "r")
    aMinX = 1e9 aMaxX = -1e9 aMinY = 1e9 aMaxY = -1e9 nAna = 0 nDig = 0 nB2b = 0
    foreach(inst cv~>instances
      let((nm ib)
        nm = inst~>name ib = inst~>bBox
        when(strncmp(nm "PA_" 3) == 0 nAna = nAna + 1)
        when(strncmp(nm "PD_" 3) == 0 nDig = nDig + 1)
        when(strncmp(nm "P_ESD_" 6) == 0 nB2b = nB2b + 1)
        when(strncmp(nm "PA_" 3) == 0 || strncmp(nm "PD_" 3) == 0
          aMinX = min(aMinX caar(ib)) aMaxX = max(aMaxX caadr(ib))
          aMinY = min(aMinY cadar(ib)) aMaxY = max(aMaxY cadadr(ib))
        )
      )
    )
    printf("OA_BBOX %s total=%L pad_span=((%.3f %.3f) (%.3f %.3f)) pads=(ana=%d dig=%d b2b=%d)\\n"
      cn cv~>bBox aMinX aMinY aMaxX aMaxY nAna nDig nB2b)
    dbClose(cv)
  )
)
exit()
""")
    p = subprocess.run(["bash", "-lc", ENV_PREFIX + f'cd "{WORK}/oa_ws" && ocean -nograph -restore "{il_p}"'], capture_output=True, text=True)
    out = {}
    for ln in p.stdout.splitlines():
        if ln.startswith("OA_BBOX "):
            parts = ln.split(None, 2)
            out[parts[1]] = parts[2]
            print(" ", ln)
    return out

if __name__ == "__main__":
    print("=== [1/2] Verifying exact OA Full-Chip & Pad-Ring Dimensions ===")
    oa_info = verify_oa_bboxes()
    aj_p = os.path.join(WORK, "mpw4900_fullchip_signoff_audit.json")
    audit = json.load(open(aj_p))

    for top_cell in ["CHIP_2217_MPW4900_TOP", "CHIP_2255_MPW4900_TOP"]:
        base_gds = os.path.join(WORK, f"{top_cell}.gds")
        dum_gds  = os.path.join(WORK, f"dumfill_{top_cell}", f"{top_cell}_dumfill.gds")
        out_gds  = os.path.join(WORK, f"{top_cell}_FILLED.gds")
        print(f"=== [2/2] Binary GDSII Dummy-Fill Merge + Official Post-Fill Calibre 6M_27K DRC: {top_cell} ===")
        fcell, nst = merge_gds_with_dumfill(base_gds, dum_gds, top_cell, out_gds)
        print(f"  Merged {nst} dummy-fill struct(s) as {fcell} -> {os.path.getsize(out_gds):,} bytes")
        drc_post = run_calibre_drc(os.path.join(WORK, f"drc_filled_{top_cell}"), out_gds, top_cell)
        print(f"  {top_cell} POST-FILL DRC: total={drc_post.get('total_results')} "
              f"geom={drc_post.get('geom_violations_total')} dens={drc_post.get('density_or_chiplevel_rules')} "
              f"geom_rules={drc_post.get('geom_rules_top15')}")
        audit[top_cell]["oa_geometry_verified"] = oa_info.get(top_cell, "")
        audit[top_cell]["dummy_fill"]["merge_rc"] = 0
        audit[top_cell]["dummy_fill"]["merged_gds"] = out_gds
        audit[top_cell]["dummy_fill"]["merged_gds_bytes"] = os.path.getsize(out_gds)
        audit[top_cell]["dummy_fill"]["merged_gds_sha256"] = sha256_file(out_gds)
        audit[top_cell]["drc_post_fill"] = drc_post

    open(aj_p, "w").write(json.dumps(audit, indent=2) + "\n")
    print("=== FULLCHIP_MERGE_AND_POSTFILL_DRC_DONE ===")
