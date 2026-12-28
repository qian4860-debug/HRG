#!/bin/bash
# ============================================================================
# Full Server ASIC Signoff Runner (Synopsys VCS + DC 180nm + PT + FM + GateSim)
# Runs completely isolated inside /home/anqi/workspace/anqi/google/adc_dig_periph_work
# NEVER touches DSH directories or golden Cadence OA libraries!
# ============================================================================
set -euo pipefail
source /home/anqi/workspace/anqi/dsh/env.sh

ROOT="${1:-/home/anqi/workspace/anqi/google/adc_dig_periph_work}"
SRC="$ROOT/rtl"
VDIR="$ROOT/vectors/regression"
RES="$ROOT/results"
mkdir -p "$RES/vcs" "$RES/dc_2255_8p0ns" "$RES/dc_2217_9p52ns" "$RES/dc_2217_8p0ns" "$RES/gate_sim"

STD_DIR="/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10"
export ADC_STD_DB_SS="$STD_DIR/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_SS_1P62V_125C.db"
export ADC_STD_DB_FF="$STD_DIR/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_FF_1P98V_M40C.db"
STD_V="$STD_DIR/VERILOG/DBH_1830AN18BA_HD1P8V_ISO.v"

VCS_FLAGS="-cpp g++-4.8 -cc gcc-4.8 -LDFLAGS -Wl,--no-as-needed -full64 -sverilog -timescale=1ns/1ps +v2k -j8 +vcs+lic+wait +incdir+$SRC/inc -l"

echo "=== [1/5] Synopsys VCS RTL Scoreboard Suite ==="
run_tb() {
    local name="$1"; shift
    local w="$RES/vcs/$name"
    mkdir -p "$w"
    (cd "$w" && vcs $VCS_FLAGS compile.log "$@" -o simv > compile.out 2>&1 && ./simv +VDIR="$VDIR" -l sim.log > sim.out 2>&1)
    echo "--- $name ---"
    tail -n 20 "$w/sim.out"
}

run_tb "vectors_14"      "$SRC"/core/*.v "$SRC/tb/tb_pipe_adc_dig_top.sv"
run_tb "spi_cdc_stress"  "$SRC/core/adc_cfg_spi_top.v" "$SRC/tb/tb_spi_cdc_stress.sv"
run_tb "rx_loopback"     "$SRC/core/adc_emi_scrambler.v" "$SRC/core/adc_bist_patgen.v" \
                         "$SRC/rx_fpga/adc_rx_descrambler.v" "$SRC/rx_fpga/adc_rx_prbs_chk.v" \
                         "$SRC/tb/tb_rx_loopback_bist.sv"
run_tb "b8_b7_pads"      "$SRC/core/adc_pwr_clk_ctrl_fsm.v" "$SRC/core/adc_out_if_formatter.v" \
                         "$SRC/beh_wrappers/beh_io_pad_cmos_lvds.v" "$SRC/beh_wrappers/beh_4level_pin_decoder.v" \
                         "$SRC/tb/tb_b8_fsm_b7_if.sv"

echo "=== [2/5] Synopsys DC DBH 180nm Synthesis (2255@8.0ns, 2217@9.52ns, 2217@8.0ns) ==="
run_dc_pt_fm() {
    local tag="$1" cid="$2" per="$3"
    local w="$RES/$tag"
    rm -rf "$w" && mkdir -p "$w"
    export ADC_SRC="$SRC" ADC_WORK="$w" ADC_CHIP_ID="$cid" ADC_CLK_PERIOD="$per" ADC_STD_DB="$ADC_STD_DB_SS"
    (cd "$w" && dc_shell -f "$SRC/syn/dbh180_dc.tcl" < /dev/null > dc.log 2>&1)
    echo "--- DC $tag (CHIP_ID=$cid, T=${per}ns) ---"
    grep -E "Critical Path|Design  WNS|Design \(Hold\)|Total cell area|Leaf Cell Count|TIM-052" "$w/qor.rpt" "$w/area.rpt" "$w/dc.log" || true

    # PrimeTime multi-corner STA (SS setup + FF hold)
    for corner in SS FF; do
        export ADC_PT_CORNER="$corner"
        (cd "$w" && pt_shell -f "$SRC/syn/dbh180_pt.tcl" < /dev/null > "pt_${corner}.log" 2>&1)
    done
    echo "--- PT $tag ---"
    grep -E "slack \(|VIOLATED" "$w/pt_SS_setup.rpt" "$w/pt_FF_hold.rpt" | head -n 6 || true

    # Formality RTL-vs-Gate LEC
    (cd "$w" && fm_shell -f "$SRC/syn/dbh180_fm.tcl" < /dev/null > fm.log 2>&1)
    echo "--- FM LEC $tag ---"
    grep -E "Verification (SUCCEEDED|FAILED)|Passing points|Failing points|Unmatched" "$w/fm.log" "$w/fm_lec_summary.rpt" | head -n 8 || true
}

run_dc_pt_fm "dc_2255_8p0ns"  0 8.000
run_dc_pt_fm "dc_2217_9p52ns" 1 9.520
run_dc_pt_fm "dc_2217_8p0ns"  1 8.000

echo "=== [5/5] Post-Synthesis Gate-Level VCS Simulation (DBH 180nm StdCells) ==="
run_gate() {
    local tag="$1" cid="$2" net="$3"
    local w="$RES/gate_sim/$tag"
    rm -rf "$w" && mkdir -p "$w"
    (cd "$w" && vcs -cpp g++-4.8 -cc gcc-4.8 -LDFLAGS -Wl,--no-as-needed -full64 -sverilog -timescale=1ns/1ps +v2k -j8 +vcs+lic+wait +nospecify +notimingchecks \
        "$STD_V" "$net" "$SRC/tb/tb_gate_oa_verify.sv" -l compile.log -o simv > compile.out 2>&1 && \
        ./simv +VDIR="$VDIR" +CHIP_ID="$cid" -l sim.log > sim.out 2>&1)
    echo "--- GATE SIM $tag ---"
    cat "$w/sim.out"
}

run_gate "gate_2255"      0 "$RES/dc_2255_8p0ns/pipe_adc_dig_top.syn.v"
run_gate "gate_2217_9p52" 1 "$RES/dc_2217_9p52ns/pipe_adc_dig_top.syn.v"
run_gate "gate_2217_8p0"  1 "$RES/dc_2217_8p0ns/pipe_adc_dig_top.syn.v"

echo "=== ALL_SERVER_SIGNOFF_FINISHED ==="
