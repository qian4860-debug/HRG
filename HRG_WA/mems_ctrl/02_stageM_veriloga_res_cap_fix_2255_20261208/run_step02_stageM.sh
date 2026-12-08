#!/usr/bin/env bash
# run_step02_stageM.sh -- Step 02 Server Runner:
#   S2v3 MIM fix (no m-division bug) + Global 3-species Resistor/Q100 fix + DLIB v2 fix
#   + Gate G-Real v2 + Verilog-A Stage M (M1..M5) & optional Stage H2 (14-bit Hybrid FFT)
#
# Usage (on Linux server mems):
#   DRY_RUN=1 bash run_step02_stageM.sh          # Default: read-only preview + deck-level A/B
#   DRY_RUN=0 bash run_step02_stageM.sh          # Commit OA fixes to mypipe2255_v1 + run all M1..M5
#   DRY_RUN=0 RUN_H2=1 bash run_step02_stageM.sh # Also run H2 256-pt (or N_FFT=1024) Hybrid-14 FFT
#
# Safety:
#   - NEVER touches golden source libs (LTC2255 / mypipe2255 / mypipe2217).
#   - Only modifies cloned working libs: mypipe2255_v1 & mypipe2255_v1_DLIB (when DRY_RUN=0).

set -euo pipefail

STEP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_ROOT="${WORK_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
TB_DIR="${TB_DIR:-$WORK_ROOT/document/tb}"
OUT_ROOT="${OUT_ROOT:-$TB_DIR/results/step02_stageM}"
TMP_DIR="${TMP_DIR:-/tmp/gate_m}"

DRY_RUN="${DRY_RUN:-1}"
RUN_H2="${RUN_H2:-0}"
FS_HZ="${FS_HZ:-10.88e6}"
IREF_UA="${IREF_UA:-10.0}"
N_FFT="${N_FFT:-256}"
M_BIN="${M_BIN:-11}"

mkdir -p "$OUT_ROOT" "$TMP_DIR"

echo "================================================================"
echo " Step 02: MIM v3 + 3-Species Res/Q100 + Verilog-A Stage M Runner"
echo " STEP_DIR = $STEP_DIR"
echo " TB_DIR   = $TB_DIR"
echo " OUT_ROOT = $OUT_ROOT"
echo " DRY_RUN  = $DRY_RUN | FS_HZ=$FS_HZ | IREF_UA=$IREF_UA | RUN_H2=$RUN_H2"
echo "================================================================"

# [0] Pre-flight lint gate on all SKILL files
echo "[0/7] Running tb_lint.py on Step 02 SKILL files..."
python3 "$TB_DIR/tb_lint.py" \
  "$STEP_DIR/tb_fix_cap_from_s_v3.il" \
  "$STEP_DIR/tb_fix_analog_res_all.il" \
  "$STEP_DIR/tb_fix_dlib_sizing_v2.il"

run_il() {
  local script="$1" key="$2" logf="$3"
  find "$WORK_ROOT/mypipe2255_v1" "$WORK_ROOT/mypipe2255_v1_DLIB" -name '*.cdslck*' -delete 2>/dev/null || true
  if [ -f "$TB_DIR/tb_run.sh" ]; then
    (cd "$WORK_ROOT" && bash "$TB_DIR/tb_run.sh" "$script" "$key" 600 "$logf" || true)
  else
    (cd "$WORK_ROOT" && virtuoso -nograph -restore "$script" > "$logf" 2>&1 || true)
  fi
}

# [1] S2v3 MIM repair (fixes m-division bug on 34/109 caps & Stage-1 C45/C49 gain 16->4)
echo "[1/7] Running tb_fix_cap_from_s_v3.il (DRY_RUN=$DRY_RUN)..."
SRC_LIB=LTC2255 FIX_LIB=mypipe2255_v1 DRY_RUN="$DRY_RUN" \
  OUT_CSV="$OUT_ROOT/cap_audit_v3_2255_v1.csv" \
  run_il "$STEP_DIR/tb_fix_cap_from_s_v3.il" "FIX_CAP_V3_DONE" "$OUT_ROOT/log_s2v3_cap.txt"
grep -E "CAP3 SUMMARY|ERROR|FIX_CAP_V3_DONE" "$OUT_ROOT/log_s2v3_cap.txt" || tail -n 20 "$OUT_ROOT/log_s2v3_cap.txt"

# [2] Global 3-species Resistor + SHA/R66 + 52.5u/1.3u unswap + BANDGAP Q100 m=8
echo "[2/7] Running tb_fix_analog_res_all.il (DRY_RUN=$DRY_RUN)..."
FIX_LIB=mypipe2255_v1 DRY_RUN="$DRY_RUN" VCM_1P8_TUNE=1 \
  OUT_CSV="$OUT_ROOT/res_fix_2255_v1.csv" \
  run_il "$STEP_DIR/tb_fix_analog_res_all.il" "FIX_RES_ALL_DONE" "$OUT_ROOT/log_res_all.txt"
grep -E "RES_ALL SUMMARY|BJT|ERROR|FIX_RES_ALL_DONE" "$OUT_ROOT/log_res_all.txt" || tail -n 20 "$OUT_ROOT/log_res_all.txt"

# [3] Clean OA DLIB sizer v2 (fixes missing parens & inverted NMOS/PMOS width)
echo "[3/7] Running tb_fix_dlib_sizing_v2.il (DRY_RUN=$DRY_RUN)..."
FIX_DLIB=mypipe2255_v1_DLIB DRY_RUN="$DRY_RUN" \
  run_il "$STEP_DIR/tb_fix_dlib_sizing_v2.il" "FIX_DLIB_V2_DONE" "$OUT_ROOT/log_dlib_v2.txt"
grep -E "DLIB_V2 SUMMARY|ERROR|FIX_DLIB_V2_DONE" "$OUT_ROOT/log_dlib_v2.txt" || tail -n 20 "$OUT_ROOT/log_dlib_v2.txt"

# [4] Fresh netlist export via ocean (if DRY_RUN=0) or reuse latest Gate G-Real source netlist
RAW_SCS="$TMP_DIR/n2255v1_step02/mypipe2255_v1/Top/spectre/schematic/netlist/input.scs"
if [ "$DRY_RUN" = "0" ] && command -v ocean >/dev/null 2>&1; then
  echo "[4/7] Exporting fresh Spectre netlist from repaired mypipe2255_v1 via ocean..."
  mkdir -p "$TMP_DIR/n2255v1_step02"
  (cd "$WORK_ROOT" && ocean -nograph <<EOF > "$OUT_ROOT/log_netlist_step02.txt" 2>&1 || true
simulator('spectre)
design("mypipe2255_v1" "Top" "schematic")
resultsDir("$TMP_DIR/n2255v1_step02")
createNetlist(?recreateAll t)
exit()
EOF
  )
fi

if [ ! -f "$RAW_SCS" ]; then
  if [ -f "/tmp/gate0/n2255v1/input.scs" ]; then
    RAW_SCS="/tmp/gate0/n2255v1/input.scs"
  elif [ -f "$TB_DIR/results/gate_greal/deck_2255v1_dc_greal.scs" ]; then
    RAW_SCS="$TB_DIR/results/gate_greal/deck_2255v1_dc_greal.scs"
  else
    echo "ERROR: Cannot locate base mypipe2255_v1 netlist!"
    exit 2
  fi
  echo "  -> Using base netlist: $RAW_SCS (deck-level patching enabled)"
fi

# [5] Build fully repaired Gate G-Real v2 deck + audit + Spectre DC verify
DECK_V3="$OUT_ROOT/deck_2255v1_step02.scs"
CAP_FLAG=()
if [ -f "$OUT_ROOT/cap_audit_v3_2255_v1.csv" ]; then
  CAP_FLAG=(--fix-cap-csv "$OUT_ROOT/cap_audit_v3_2255_v1.csv")
fi

echo "[5/7] Building Gate G-Real v2 deck via tb_deck_v3.py..."
python3 "$STEP_DIR/tb_deck_v3.py" "$RAW_SCS" \
  --family 2255 \
  --fix-body --unify-1p8v --fix-lmin --fix-res --fix-res-global --fix-wl --fix-dlib \
  "${CAP_FLAG[@]}" \
  --tie-top-dc --vdd 1.8 --soa --dc \
  --out "$DECK_V3"

if [ -f "$TB_DIR/tb_netlist_audit.py" ]; then
  python3 "$TB_DIR/tb_netlist_audit.py" "$DECK_V3" \
    --tag step02_2255v1 --out "$OUT_ROOT" \
    --expect-1p8v-core --check-core-res || true
fi

echo "  -> Running Gate G-Real v2 Top DC..."
spectre +mt=1 -format psfascii "$DECK_V3" \
  =log "$OUT_ROOT/dc_step02.log" \
  -raw "$TMP_DIR/dc_step02.raw" || true
if [ -f "$TB_DIR/tb_check_dc.py" ]; then
  python3 "$TB_DIR/tb_check_dc.py" \
    "$OUT_ROOT/dc_step02.log" \
    --out-json "$OUT_ROOT/gate_g9_step02.json" || true
fi

# [6] Generate all Verilog-A + Spectre benches for Stage M & Stage H
BENCH_DIR="$OUT_ROOT/benches"
echo "[6/7] Generating Verilog-A Stage M/H benches in $BENCH_DIR..."
python3 "$STEP_DIR/tb_bench_va.py" "$DECK_V3" \
  --bench all \
  --va-dir "$STEP_DIR" \
  --out-dir "$BENCH_DIR" \
  --vdd 1.8 --fs "$FS_HZ" --iref-uA "$IREF_UA" \
  --n-fft "$N_FFT" --m-bin "$M_BIN"

# [7] Execute Stage M1..M5 benches sequentially (and optional H2)
echo "[7/7] Running Stage M1..M5 Spectre + Verilog-A simulations..."
BENCHES=(m1_ref_dc_tran m2_bias_mode m3_sha_stb3loop m3_sha_cmfb_tran m4_ish_tran_m1 m5_stage1_65pt)
if [ "$RUN_H2" = "1" ]; then
  BENCHES+=(h2_top_hybrid14)
fi

for b in "${BENCHES[@]}"; do
  echo "  >>> Running tb_${b}.scs ..."
  spectre +mt=1 -format psfascii "$BENCH_DIR/tb_${b}.scs" \
    =log "$OUT_ROOT/log_${b}.txt" \
    -raw "$TMP_DIR/raw_${b}" || true
  grep -E "errors|warnings|Convergence|Total time|ahdlcmi|Phase Margin|Gain Margin" \
    "$OUT_ROOT/log_${b}.txt" | tail -n 12 || true
done

# Post-process H2 FFT if CSV generated
if [ -f "$BENCH_DIR/hybrid14_fft.csv" ]; then
  echo "  >>> Running pure-Python tb_fft.py on hybrid14_fft.csv ..."
  python3 "$STEP_DIR/tb_fft.py" "$BENCH_DIR/hybrid14_fft.csv" \
    --col comb_14b --window rect \
    --json-out "$OUT_ROOT/h2_hybrid14_fft.json" || true
fi

echo "================================================================"
echo " Step 02 COMPLETE! Outputs archived in: $OUT_ROOT"
echo " Copy $OUT_ROOT back to G:\\HRG_WA\\MEMS_md\\tb\\results\\ for Round-4 review."
echo "================================================================"
