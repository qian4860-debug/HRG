#!/bin/bash
set -u
source /home/anqi/workspace/anqi/dsh/env.sh
ROOT=/home/anqi/workspace/anqi/google/adc_dig_periph_work
SRC=$ROOT/rtl
RES=$ROOT/results
STD_DIR="/mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/IP/DBH_STD_1830AN18BA_HD1P8V_ISO_24Q2_V3.9.10"
export ADC_STD_DB_SS="$STD_DIR/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_SS_1P62V_125C.db"
export ADC_STD_DB_FF="$STD_DIR/LIBERTY/DBH_1830AN18BA_HD1P8V_ISO_FF_1P98V_M40C.db"

run_one() {
    local tag="$1" cid="$2" per="$3"
    local w="$RES/$tag"
    rm -rf "$w" && mkdir -p "$w"
    export ADC_SRC="$SRC" ADC_WORK="$w" ADC_CHIP_ID="$cid" ADC_CLK_PERIOD="$per" ADC_STD_DB="$ADC_STD_DB_SS"
    (cd "$w" && dc_shell -f "$SRC/syn/dbh180_dc.tcl" < /dev/null > dc.log 2>&1)
    echo "================ $tag (CHIP_ID=$cid, T=${per}ns) ================"
    grep -E "Critical Path|Design  WNS|Design \(Hold\)|Total cell area|Leaf Cell Count|Sequential Cell Count|TIM-052" "$w/qor.rpt" "$w/area.rpt" "$w/dc.log" 2>/dev/null | head -n 16 || true
    for corner in SS FF; do
        export ADC_PT_CORNER="$corner"
        (cd "$w" && pt_shell -f "$SRC/syn/dbh180_pt.tcl" < /dev/null > "pt_${corner}.log" 2>&1)
    done
    echo "--- PT SS setup / FF hold ---"
    grep -E "slack \(|VIOLATED" "$w/pt_SS_setup.rpt" | head -n 3 || true
    grep -E "slack \(|VIOLATED" "$w/pt_FF_hold.rpt"  | head -n 3 || true
    (cd "$w" && fm_shell -f "$SRC/syn/dbh180_fm.tcl" < /dev/null > fm.log 2>&1)
    echo "--- FM LEC ---"
    grep -E "Verification (SUCCEEDED|FAILED)|Passing points|Failing points|Unmatched" "$w/fm.log" "$w/fm_lec_summary.rpt" 2>/dev/null | head -n 8 || true
}

run_one "dc_2255_8p0ns"  0 8.000
run_one "dc_2217_9p52ns" 1 9.520
run_one "dc_2217_8p0ns"  1 8.000
echo "=== ALL_3_DC_PT_FM_COMPLETE ==="
