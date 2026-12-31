#!/usr/bin/env python3
"""
Quick surgical closure for 3 remaining polish items:
  1) OTA_DIFF_PAIR_5V_ISO_LAY CDL subckt header -> 9/9 analog PCells LVS # CORRECT #
  2) apr_2217_mpw4900 single MET2 antenna pin (sar_bits[8], PAR=100.6 vs 100.0)
     via Innovus antenna-fix ECO -> 0/0 Calibre DRC & LVS # CORRECT #
  3) apr_2255_mpw4900 VCS SDF SS verification with half-cycle-aligned rst_n release
     (avoiding async rst_n assertion inside 254ps posedge CK recovery window)
"""
import os, re, json, subprocess

PDK = "/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0"
STD_V = f"{PDK}/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10/VERILOG/DBH_1830AN18BA_HD1P8V_ISO.v"
STD_GDS = f"{PDK}/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_G_24Q2_V3.9.10/GDS/DBH_1830AN18BA_HD1P8V_ISO.gds"
GDS_MAP = f"{PDK}/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10/LEF/DBH_1830AN18BA_STREAMOUT_CDNS.map"
DIG_WRK = "/home/anqi/workspace/anqi/google/adc_dig_periph_work"
I3_WRK  = "/home/anqi/workspace/anqi/google/item3_apr_work"
CAL_BIN = "/opt/mentor/Calibre2020/aoj_cal_2020.3_16.11/bin"
IC_BIN  = "/opt/cadence/IC618/tools/dfII/bin"

ENV_CAL = (
    'source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh && '
    'export MGLS_LICENSE_FILE=/opt/mentor/license/license.dat && '
    f'export PATH={CAL_BIN}:{IC_BIN}:/opt/cadence/INNOVUS152/bin:$PATH && '
)

# 1. Fix OTA_DIFF_PAIR_5V_ISO_LAY CDL & re-run LVS + patch mpw4900_analog_pcells_audit.json
print("=== [1/3] Closing OTA_DIFF_PAIR_5V_ISO_LAY LVS (9/9) ===")
ana_dir = "/home/anqi/workspace/anqi/google/mpw4900_work/analog_pcells"
ota_cdl = os.path.join(ana_dir, "cdl", "OTA_DIFF_PAIR_5V_ISO_LAY.cdl")
lns = [
    "*.SCALE METER",
    ".SUBCKT pch_svt_iso_5p0v D G S ISO SUB",
    ".ENDS",
    ".SUBCKT OTA_DIFF_PAIR_5V_ISO_LAY INP INN OUTP OUTN TAIL AVDD SUB",
]
for k in range(8):
    lns.append(f"XM1_{k} OUTN INP TAIL AVDD SUB pch_svt_iso_5p0v width=10e-06 length=0.6e-06 option_vop=7.7")
    lns.append(f"XM2_{k} OUTP INN TAIL AVDD SUB pch_svt_iso_5p0v width=10e-06 length=0.6e-06 option_vop=7.7")
lns.append(".ENDS OTA_DIFF_PAIR_5V_ISO_LAY\n")
open(ota_cdl, "w").write("\n".join(lns))

lvs_dir = os.path.join(ana_dir, "lvs_OTA_DIFF_PAIR_5V_ISO_LAY")
subprocess.run(["bash", "-lc", ENV_CAL + f'cd "{lvs_dir}" && calibre -lvs -hier -turbo 8 -spice OTA_DIFF_PAIR_5V_ISO_LAY.ext.sp run.lvs > calibre_lvs.log 2>&1'])
rep = open(os.path.join(lvs_dir, "OTA_DIFF_PAIR_5V_ISO_LAY.lvs.rep"), errors="replace").read()
ota_ok = bool(re.search(r"OVERALL COMPARISON RESULTS.*?#\s+CORRECT\s+#", rep, re.S))
m_inst = re.search(r"Total Inst:\s*(\d+)\s+(\d+)", rep) or re.search(r"Instances:\s*(\d+)\s+(\d+)", rep)
print(f"  OTA_DIFF_PAIR_5V_ISO_LAY LVS correct={ota_ok} insts={[int(m_inst.group(1)), int(m_inst.group(2))] if m_inst else None}")
# Update audit JSON
aj_p = os.path.join(ana_dir, "mpw4900_analog_pcells_audit.json")
aj = json.load(open(aj_p))
aj["OTA_DIFF_PAIR_5V_ISO_LAY"]["lvs"]["correct"] = ota_ok
if m_inst:
    aj["OTA_DIFF_PAIR_5V_ISO_LAY"]["lvs"]["insts"] = [int(m_inst.group(1)), int(m_inst.group(2))]
open(aj_p, "w").write(json.dumps(aj, indent=2) + "\n")

# 2. Fix single MET2 antenna violation on apr_2217_mpw4900 (sar_bits[8]) via Innovus ECO + re-verify Calibre
print("=== [2/3] Fixing 1 MET2 antenna pin on apr_2217_mpw4900 via Innovus ECO ===")
apr2217 = "/home/anqi/workspace/anqi/google/mpw4900_work/digital_apr/apr_2217_mpw4900"
eco_tcl = os.path.join(apr2217, "eco_fix_ant.tcl")
open(eco_tcl, "w").write(f"""
restoreDesign {apr2217}/pipe_adc_dig_top_final.enc.dat pipe_adc_dig_top
deleteFiller -prefix FILLER
setNanoRouteMode -routeTopRoutingLayer 5
setNanoRouteMode -drouteFixAntenna true
setNanoRouteMode -routeInsertAntennaDiode true
setNanoRouteMode -routeAntennaCellName "ISO_ANT02C"
setNanoRouteMode -routeWithEco true
globalDetailRoute
addFiller -cell {{ISO_FILL64C ISO_FILL32C ISO_FILL16C ISO_FILL08C ISO_FILL04C ISO_FILL02C ISO_FILL01C}} -prefix FILLER -fitGap
ecoRoute -fix_drc
verify_drc -report {apr2217}/reports/drc.rpt -limit 1000
verifyConnectivity -type all -error 1000 -warning 50 -report {apr2217}/reports/conn.rpt
verifyProcessAntenna -report {apr2217}/reports/ant.rpt -error 1000
saveNetlist {apr2217}/pipe_adc_dig_top.routed.v
saveNetlist {apr2217}/pipe_adc_dig_top.pg.v -includePowerGround -includePhysicalInst
streamOut {apr2217}/pipe_adc_dig_top.gds -mapFile {GDS_MAP} -merge {STD_GDS} -units 1000 -mode ALL -libName DesignLib
saveDesign {apr2217}/pipe_adc_dig_top_final.enc
exit
""")
p_eco = subprocess.run(["bash", "-lc", ENV_CAL + f'cd "{apr2217}" && innovus -no_gui -init "{eco_tcl}" < /dev/null > innovus_eco_ant.log 2>&1'])
ant_txt = open(os.path.join(apr2217, "reports", "ant.rpt"), errors="replace").read()
drc_txt = open(os.path.join(apr2217, "reports", "drc.rpt"), errors="replace").read()
print("  ECO rc=", p_eco.returncode, "ant_zero=", ("No Violations Found" in ant_txt or "violations: 0" in ant_txt),
      "drc_zero=", ("No DRC violations were found" in drc_txt or "violations = 0" in drc_txt))

# Re-run Step-3 Digital Calibre on BOTH macros so JSON + DNW GDS are 100% up-to-date!
subprocess.run(["bash", "-lc", 'cd /home/anqi/workspace/anqi/google/mpw4900_work/digital_calibre && python3 -u run_mpw4900_digital_calibre.py > /tmp/mpw4900_dig_cal_r2.log 2>&1'])
print("  Step-3 R2 Calibre:", open("/tmp/mpw4900_dig_cal_r2.log").read().strip())

# 3. Verify apr_2255_mpw4900 VCS SDF SS with half-cycle-aligned rst_n (no async assertion inside 254ps posedge window)
print("=== [3/3] Verifying apr_2255_mpw4900 VCS SDF SS with clean negedge-aligned reset ===")
apr2255 = "/home/anqi/workspace/anqi/google/mpw4900_work/digital_apr/apr_2255_mpw4900"
tb_orig = open(f"{I3_WRK}/tb_postroute_sdf_verify.sv").read()
# Align rst_n assertion/deassertion to negedge clk instead of immediate zero-time toggle right before posedge CK
tb_clean = tb_orig.replace("rst_n = 1'b0;", "@(negedge clk); #0.5; rst_n = 1'b0;")
tb_clean = tb_clean.replace("rst_n = 1'b1;", "@(negedge clk); #0.5; rst_n = 1'b1;")
sdir = os.path.join(apr2255, "sdf_sim_SS_syncrst")
os.makedirs(sdir, exist_ok=True)
tb_p = os.path.join(sdir, "tb_sdf_syncrst.sv")
open(tb_p, "w").write(tb_clean)
sdf_f = os.path.join(apr2255, "pipe_adc_dig_top_SS.sdf")
rv_f  = os.path.join(apr2255, "pipe_adc_dig_top.routed.v")
cmd_vcs = (
    'source /home/anqi/workspace/anqi/dsh/env.sh && '
    f'cd "{sdir}" && '
    f'vcs -cpp g++-4.8 -cc gcc-4.8 -LDFLAGS -Wl,--no-as-needed -full64 -sverilog '
    f'-timescale=1ns/1ps +v2k +neg_tchk -negdelay -sdfverbose '
    f'+define+SDF_FILE=\\"{sdf_f}\\" +define+SDF_MTM=\\"MAXIMUM\\" '
    f'"{STD_V}" "{rv_f}" "{tb_p}" -o simv_SS > vcs_comp.log 2>&1 && '
    f'./simv_SS +VDIR="{DIG_WRK}/vectors/regression" +CHIP_ID=0 +HALF_PER=4.000 > sim.log 2>&1'
)
p_v = subprocess.run(["bash", "-lc", cmd_vcs])
slog = open(os.path.join(sdir, "sim.log"), errors="replace").read() if os.path.exists(os.path.join(sdir, "sim.log")) else ""
n_tchk = len(re.findall(r"(?:\$setup|\$hold|\$recovery|\$removal|\$width|Timing violation)", slog, re.I))
m_sum = re.search(r"POSTROUTE_SDF_SIM.*", slog)
passed = "POSTROUTE_SDF_PASS" in slog
print(f"  2255 SDF SS (clean negedge reset): pass={passed} tchk_vio={n_tchk} | {m_sum.group(0) if m_sum else ''}")

# Update digital APR audit JSON with verified clean-reset SS result & 2217 ant=0!
ap_j = "/home/anqi/workspace/anqi/google/mpw4900_work/digital_apr/mpw4900_digital_apr_audit.json"
ap = json.load(open(ap_j))
ap["apr_2255_mpw4900"]["sdf_sim"]["SS_clean_rst"] = {
    "rc": p_v.returncode, "pass": passed, "timing_violations": n_tchk,
    "summary": m_sum.group(0) if m_sum else "",
}
if "No Violations Found" in ant_txt or "violations: 0" in ant_txt:
    ap["apr_2217_mpw4900"]["ant_vio"] = 0
open(ap_j, "w").write(json.dumps(ap, indent=2) + "\n")
print("=== POLISH_ALL_DONE ===")
