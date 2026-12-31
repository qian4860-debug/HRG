#!/usr/bin/env python3
"""
Step 30 Part A: Re-run Long-Strip Digital APR (Innovus 15.2) + PT SPEF STA +
Formality Post-Route LEC + VCS Post-Route SDF Gate-Sim for BOTH MPW-4900 chips:
  - apr_2255_mpw4900 (CHIP_ID=0, 125 MHz / 8.00 ns, Strip Die 1120 x 360 um)
  - apr_2217_mpw4900 (CHIP_ID=1, 105 MHz / 9.52 ns, Strip Die 1240 x 360 um)
"""
import os, sys, re, json, hashlib, subprocess

PDK_STD = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10"
LIB_SS  = f"{PDK_STD}/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_SS_1P62V_125C.db"
LIB_FF  = f"{PDK_STD}/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_FF_1P98V_M40C.db"
STD_V   = f"{PDK_STD}/VERILOG/DBH_1830AN18BA_HD1P8V_ISO.v"
DIG_WRK = "/home/anqi/workspace/anqi/google/adc_dig_periph_work"
I3_WRK  = "/home/anqi/workspace/anqi/google/item3_apr_work"

TARGETS = [
    {"tag": "apr_2255_mpw4900", "chip_id": 0, "half_per": 4.000, "die_w": 1120.0, "die_h": 360.0,
     "dc_dir": f"{DIG_WRK}/results/dc_2255_8p0ns"},
    {"tag": "apr_2217_mpw4900", "chip_id": 1, "half_per": 4.760, "die_w": 1240.0, "die_h": 360.0,
     "dc_dir": f"{DIG_WRK}/results/dc_2217_9p52ns"},
]

def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for ch in iter(lambda: f.read(65536), b""):
            h.update(ch)
    return h.hexdigest()

def parse_innovus_verify(path, kind):
    if not os.path.exists(path): return None
    t = open(path, errors="replace").read()
    if kind == "drc":
        m = re.search(r"Total number of violations\s*=\s*(\d+)", t)
        if m: return int(m.group(1))
        if "No DRC violations were found" in t: return 0
    elif kind == "conn":
        m = re.search(r"Found\s+(\d+)\s+problems", t)
        if m: return int(m.group(1))
        if "Found no problems or warnings" in t: return 0
    elif kind == "ant":
        m = re.search(r"Total number of process antenna violations\s*=\s*(\d+)", t)
        if m: return int(m.group(1))
        if "No Violations Found" in t: return 0
    return -1

def parse_pt_slack(path):
    if not os.path.exists(path): return {"status": "MISSING", "slack": None}
    t = open(path, errors="replace").read()
    m = re.search(r"slack\s+\((MET|VIOLATED)\)\s+([-+0-9.eE]+)", t)
    return {"status": m.group(1), "slack": float(m.group(2))} if m else {"status": "UNCONSTRAINED", "slack": None}

def parse_summary(path):
    out = {}
    if not os.path.exists(path): return out
    t = open(path, errors="replace").read()
    for k, pat in [
        ("die_area_um2", r"Total area of Chip:\s*([0-9.]+)\s*um\^2"),
        ("core_area_um2", r"Total area of Core:\s*([0-9.]+)\s*um\^2"),
        ("stdcell_area_um2", r"Total area of Standard cells:\s*([0-9.]+)\s*um\^2"),
        ("total_wirelength_um", r"Total wire length:\s*([0-9.]+)\s*um"),
    ]:
        m = re.search(pat, t)
        if m: out[k] = float(m.group(1))
    return out

def run_target(work, tgt):
    tag = tgt["tag"]
    cid = tgt["chip_id"]
    out = os.path.join(work, tag)
    os.makedirs(out, exist_ok=True)
    syn_v = os.path.join(tgt["dc_dir"], "pipe_adc_dig_top.syn.v")
    sdc   = os.path.join(tgt["dc_dir"], "pipe_adc_dig_top.sdc")
    res = {"tag": tag, "chip_id": cid, "die_w_um": tgt["die_w"], "die_h_um": tgt["die_h"], "out_dir": out}

    # 1. Innovus 15.2 APR
    print(f"=== [1/4] Innovus 15.2 Strip APR: {tag} ({tgt['die_w']}x{tgt['die_h']} um) ===")
    cmd_inv = (
        'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && '
        'export PATH=/opt/cadence/INNOVUS152/bin:$PATH && '
        f'export APR_TAG="{tag}" APR_SYN_V="{syn_v}" APR_SDC="{sdc}" APR_OUT_DIR="{out}" '
        f'APR_DIE_W="{tgt["die_w"]}" APR_DIE_H="{tgt["die_h"]}" && '
        f'cd "{out}" && innovus -no_gui -init "{work}/run_innovus_mpw4900.tcl" < /dev/null > innovus.log 2>&1'
    )
    p = subprocess.run(["bash", "-lc", cmd_inv])
    res["innovus_rc"] = p.returncode
    res["drc_vio"]  = parse_innovus_verify(os.path.join(out, "reports", "drc.rpt"), "drc")
    res["conn_vio"] = parse_innovus_verify(os.path.join(out, "reports", "conn.rpt"), "conn")
    res["ant_vio"]  = parse_innovus_verify(os.path.join(out, "reports", "ant.rpt"), "ant")
    res["summary"]  = parse_summary(os.path.join(out, "reports", "summary.rpt"))
    gds_p = os.path.join(out, "pipe_adc_dig_top.gds")
    if os.path.exists(gds_p):
        res["gds_bytes"] = os.path.getsize(gds_p)
        res["gds_sha256"] = sha256_file(gds_p)
    print(f"  Innovus rc={p.returncode} drc={res['drc_vio']} conn={res['conn_vio']} ant={res['ant_vio']} gds={res.get('gds_bytes',0)}")

    routed_v = os.path.join(out, "pipe_adc_dig_top.routed.v")
    if not os.path.exists(routed_v):
        print(f"  ERROR: {routed_v} missing!")
        return res

    # 2. PrimeTime Post-Route SPEF STA (SS & FF) + SDF export
    print(f"=== [2/4] PrimeTime Post-Route SPEF STA: {tag} ===")
    res["pt"] = {}
    for corner, lib_db, spef_ext in [("SS", LIB_SS, "rcss"), ("FF", LIB_FF, "rcff")]:
        spef = os.path.join(out, f"pipe_adc_dig_top.{spef_ext}.spef")
        cmd_pt = (
            'source /home/anqi/workspace/anqi/dsh/env.sh && '
            f'export PT_CORNER="{corner}" PT_NETLIST="{routed_v}" PT_SDC="{sdc}" '
            f'PT_SPEF="{spef}" PT_LIB_DB="{lib_db}" PT_OUT_DIR="{out}" && '
            f'cd "{out}" && pt_shell -f "{I3_WRK}/pt_postroute_spef.tcl" < /dev/null > pt_{corner}.log 2>&1'
        )
        p2 = subprocess.run(["bash", "-lc", cmd_pt])
        vio_txt = open(os.path.join(out, f"pt_{corner}_vio.rpt"), errors="replace").read() if os.path.exists(os.path.join(out, f"pt_{corner}_vio.rpt")) else ""
        n_vio = len(re.findall(r"VIOLATED", vio_txt))
        res["pt"][corner] = {
            "rc": p2.returncode,
            "setup": parse_pt_slack(os.path.join(out, f"pt_{corner}_setup.rpt")),
            "hold":  parse_pt_slack(os.path.join(out, f"pt_{corner}_hold.rpt")),
            "all_violators_count": n_vio,
        }
        print(f"  PT {corner}: setup={res['pt'][corner]['setup']} hold={res['pt'][corner]['hold']} vio={n_vio}")

    # 3. Formality Post-Route LEC
    print(f"=== [3/4] Formality Post-Route LEC: {tag} ===")
    svf_f = os.path.join(tgt["dc_dir"], "pipe_adc_dig_top.svf")
    cmd_fm = (
        'source /home/anqi/workspace/anqi/dsh/env.sh && '
        f'export FM_RTL_DIR="{DIG_WRK}/rtl" FM_CHIP_ID="{cid}" FM_IMP_V="{routed_v}" '
        f'FM_LIB_DB="{LIB_SS}" FM_OUT_DIR="{out}" FM_SVF="{svf_f}" && '
        f'cd "{out}" && fm_shell -f "{I3_WRK}/fm_postroute_lec.tcl" < /dev/null > fm_postroute.log 2>&1'
    )
    p3 = subprocess.run(["bash", "-lc", cmd_fm])
    fmlog = open(os.path.join(out, "fm_postroute.log"), errors="replace").read() if os.path.exists(os.path.join(out, "fm_postroute.log")) else ""
    res["fm_lec"] = {"rc": p3.returncode, "succeeded": "Verification SUCCEEDED" in fmlog}
    print(f"  Formality Post-Route LEC: succeeded={res['fm_lec']['succeeded']}")

    # 4. VCS Post-Route SDF Gate-Sim (SS MAX & FF MIN)
    print(f"=== [4/4] VCS Post-Route SDF Gate-Sim: {tag} ===")
    res["sdf_sim"] = {}
    for corner, mtm in [("SS", "MAXIMUM"), ("FF", "MINIMUM")]:
        sdf_f = os.path.join(out, f"pipe_adc_dig_top_{corner}.sdf")
        sdir = os.path.join(out, f"sdf_sim_{corner}")
        os.makedirs(sdir, exist_ok=True)
        cmd_vcs = (
            'source /home/anqi/workspace/anqi/dsh/env.sh && '
            f'cd "{sdir}" && '
            f'vcs -cpp g++-4.8 -cc gcc-4.8 -LDFLAGS -Wl,--no-as-needed -full64 -sverilog '
            f'-timescale=1ns/1ps +v2k +neg_tchk -negdelay -sdfverbose '
            f'+define+SDF_FILE=\\"{sdf_f}\\" +define+SDF_MTM=\\"{mtm}\\" '
            f'"{STD_V}" "{routed_v}" "{I3_WRK}/tb_postroute_sdf_verify.sv" -o simv_{corner} > vcs_comp.log 2>&1 && '
            f'./simv_{corner} +VDIR="{DIG_WRK}/vectors/regression" +CHIP_ID={cid} +HALF_PER={tgt["half_per"]} > sim.log 2>&1'
        )
        p4 = subprocess.run(["bash", "-lc", cmd_vcs])
        slog = open(os.path.join(sdir, "sim.log"), errors="replace").read() if os.path.exists(os.path.join(sdir, "sim.log")) else ""
        n_tchk = len(re.findall(r"(?:\$setup|\$hold|\$recovery|\$removal|\$width|Timing violation)", slog, re.I))
        passed = "POSTROUTE_SDF_PASS" in slog
        m_sum = re.search(r"POSTROUTE_SDF_SIM.*", slog)
        res["sdf_sim"][corner] = {
            "rc": p4.returncode, "pass": passed, "timing_violations": n_tchk,
            "summary": m_sum.group(0) if m_sum else "",
        }
        print(f"  VCS SDF {corner} ({mtm}): pass={passed} tchk_vio={n_tchk} | {res['sdf_sim'][corner]['summary']}")
    return res

if __name__ == "__main__":
    work = sys.argv[1] if len(sys.argv) > 1 else "/home/anqi/workspace/anqi/google/mpw4900_work/digital_apr"
    os.makedirs(work, exist_ok=True)
    audit = {}
    for tgt in TARGETS:
        audit[tgt["tag"]] = run_target(work, tgt)
    open(os.path.join(work, "mpw4900_digital_apr_audit.json"), "w").write(json.dumps(audit, indent=2) + "\n")
    print("=== MPW4900_DIGITAL_APR_ALL_DONE ===")
    print(json.dumps(audit, indent=2))
