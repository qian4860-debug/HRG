#!/bin/bash
# run_step01_gate_greal.sh -- One-click Linux deployment & execution driver for
# Stage P -> Gate G-Real (google_md/10).
#
# Run on the Virtuoso/Spectre Linux server from the `mypipe` project root:
#   cd /mnt/data/anqi/aq_pipeline/mypipe
#   bash /path/to/01_stageP_gateGReal_2255_2217_20261207/run_step01_gate_greal.sh
#
# Modes (env vars):
#   DRY_RUN=1 (default) : installs scripts, runs lint/syntax checks, audits existing
#                         v1s3 MIMs, runs S2 & S3 in DRY_RUN=1, exports read-only
#                         power_map_2217.json, and runs deck-level Gate G-Real DC!
#   DRY_RUN=0           : additionally writes S2 (from SRC_LIB=LTC2255) & S3 into
#                         clone library mypipe2255_v1(+_DLIB), re-exports fresh
#                         OCEAN netlist, then runs full Gate G-Real DC + SOA!
#
# Strict Red-Line 1: NEVER writes to golden libraries mypipe2255 / mypipe2217.
set -euo pipefail

STEP_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJ="${PROJ:-/mnt/data/anqi/aq_pipeline/mypipe}"
TB_DIR="$PROJ/document/tb"
OUT_DIR="$TB_DIR/results/gate_greal"
TMP_DIR="/tmp/gate_greal"
DRY_RUN="${DRY_RUN:-1}"

mkdir -p "$OUT_DIR" "$TMP_DIR"

echo "========================================================================"
echo "[Step 01] Stage P -> Gate G-Real | PROJ=$PROJ | DRY_RUN=$DRY_RUN"
echo "========================================================================"

echo "[1/8] Deploying v2 scripts into $TB_DIR (backing up originals to $TMP_DIR/bak)"
mkdir -p "$TMP_DIR/bak"
for f in tb_deck.py tb_netlist_audit.py tb_check_dc.py \
         tb_fix_cap_from_s.il tb_fix_s3.il tb_export_2217_power_map.il; do
    if [ -f "$TB_DIR/$f" ]; then
        cp -f "$TB_DIR/$f" "$TMP_DIR/bak/$f"
    fi
    cp -f "$STEP_DIR/$f" "$TB_DIR/$f"
done
chmod +x "$TB_DIR/tb_deck.py" "$TB_DIR/tb_netlist_audit.py" "$TB_DIR/tb_check_dc.py"

echo "[2/8] Static gate: py_compile + tb_lint.py on all deployed scripts"
python3 -m py_compile "$TB_DIR/tb_deck.py" "$TB_DIR/tb_netlist_audit.py" "$TB_DIR/tb_check_dc.py"
python3 "$TB_DIR/tb_lint.py" \
    "$TB_DIR/tb_fix_cap_from_s.il" \
    "$TB_DIR/tb_fix_s3.il" \
    "$TB_DIR/tb_export_2217_power_map.il"

echo "[3/8] Forensic check of current mypipe2255_v1 MIM lines (before S2 v2)"
if [ -f /tmp/gate0/n2255v1/input.scs ]; then
    grep -m 15 "cap_mim_m3m4_1f" /tmp/gate0/n2255v1/input.scs | tee "$OUT_DIR/pre_s2_cap_sample.txt" || true
else
    echo "  (note: /tmp/gate0/n2255v1/input.scs not found; will generate fresh below)"
fi

echo "[4/8] Running S2 (tb_fix_cap_from_s.il v2, SRC_LIB=LTC2255, DRY_RUN=$DRY_RUN)"
cd "$PROJ"
SRC_LIB=LTC2255 FIX_LIB=mypipe2255_v1 DRY_RUN="$DRY_RUN" \
    OUT_CSV="$OUT_DIR/cap_audit_2255_v1.csv" \
    bash "$TB_DIR/tb_run.sh" "$TB_DIR/tb_fix_cap_from_s.il" FIX_CAP_DONE 1200 "$TMP_DIR/s2_cap.log"

echo "[5/8] Running S3 (tb_fix_s3.il v2: Lmin + D2 res + M119 W/L, DRY_RUN=$DRY_RUN)"
FIX_LIB=mypipe2255_v1 FIX_DLIB=mypipe2255_v1_DLIB MODE=B1 DRY_RUN="$DRY_RUN" \
    bash "$TB_DIR/tb_run.sh" "$TB_DIR/tb_fix_s3.il" FIX_S3_DONE 1200 "$TMP_DIR/s3_fix.log"

echo "[6/8] Exporting fresh OCEAN netlist for mypipe2255_v1/Top"
mkdir -p "$TMP_DIR/n2255v1"
cat > "$TMP_DIR/n2255v1.ocn" <<'EOF'
simulator('spectre)
design("mypipe2255_v1" "Top" "schematic")
createNetlist(?recreateAll t ?display nil)
exit()
EOF
# Use existing /tmp/gate0/n2255v1.ocn if present to match workspace OCEAN setup
OCN_2255="/tmp/gate0/n2255v1.ocn"
if [ ! -f "$OCN_2255" ]; then
    OCN_2255="$TMP_DIR/n2255v1.ocn"
fi
bash -c "source /tmp/cdsenv.sh; unset LM_LICENSE_FILE; \
    export CDS_LIC_FILE=/opt/cadence/IC618/share/license/license.dat; \
    ocean -nograph < \"$OCN_2255\" > \"$TMP_DIR/ocean_2255v1.log\" 2>&1"

NET_2255="/tmp/gate0/n2255v1/input.scs"
if [ ! -f "$NET_2255" ]; then
    NET_2255="$(find "$PROJ" /tmp -maxdepth 5 -path '*2255*' -name 'input.scs' -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | cut -d' ' -f2-)"
fi
echo "  Using netlist: $NET_2255"

echo "[7/8] Assembling powered Gate G-Real deck + running G0-G8 audit + Spectre DC + G9"
DECK_2255="$OUT_DIR/deck_2255v1_dc_greal.scs"
python3 "$TB_DIR/tb_deck.py" \
    --in "$NET_2255" \
    --out "$DECK_2255" \
    --project 2255 \
    --unify-1p8v --fix-lmin --fix-res --fix-wl --fix-dlib --tie-top-dc \
    --soa \
    --source 'VDD2!=1.8' --source 'VDD1!=1.8' --source 'P!=1.8' \
    --source 'GND1!=0' --source 'G!=0' \
    --analysis dc

python3 "$TB_DIR/tb_netlist_audit.py" "$DECK_2255" \
    --tag greal_2255v1 --out "$OUT_DIR" \
    --expect-1p8v-core --check-core-res

bash -c "source /tmp/cdsenv.sh; unset LM_LICENSE_FILE; \
    export CDS_LIC_FILE=/opt/cadence/IC618/share/license/license.dat; \
    /opt/cadence/SPECTRE211/tools/bin/spectre -64 \
    -raw \"$TMP_DIR/dc_greal.raw\" \"$DECK_2255\" > \"$OUT_DIR/dc_greal.log\" 2>&1"

LD_LIBRARY_PATH= python3 "$PROJ/document/mypipe2217_project/document/soa_report.py" \
    "$TMP_DIR/dc_greal.raw" --csv "$OUT_DIR/soa_greal.csv"

python3 "$TB_DIR/tb_check_dc.py" "$OUT_DIR/dc_greal.log" \
    --soa-csv "$OUT_DIR/soa_greal.csv" \
    --min-current 1e-5 \
    --out-json "$OUT_DIR/gate_g9_2255v1.json"

echo "[8/8] Stage K1 (READ-ONLY): Exporting exact OA power_map_2217.json & auditing 2217 deck"
SCAN_LIB=mypipe2217 SCAN_DLIB=mypipe2217_DLIB \
    OUT_JSON="$OUT_DIR/power_map_2217.json" \
    bash "$TB_DIR/tb_run.sh" "$TB_DIR/tb_export_2217_power_map.il" POWER_MAP_DONE 900 "$TMP_DIR/pmap2217.log"

NET_2217="/tmp/gate0/n2217/input.scs"
if [ ! -f "$NET_2217" ]; then
    NET_2217="$PROJ/document/mypipe2217_project/document/netlist_2217_top.scs"
fi
if [ -f "$NET_2217" ]; then
    DECK_2217="$OUT_DIR/deck_2217_pmap_check.scs"
    python3 "$TB_DIR/tb_deck.py" \
        --in "$NET_2217" \
        --out "$DECK_2217" \
        --project 2217 \
        --power-map "$OUT_DIR/power_map_2217.json" \
        --fix-lmin --fix-res --fix-dlib
    python3 "$TB_DIR/tb_netlist_audit.py" "$DECK_2217" \
        --tag greal_2217_pmap --out "$OUT_DIR" --check-core-res || true
fi

echo "========================================================================"
echo "[Step 01 DONE] Artifacts saved in: $OUT_DIR"
echo "Sync $OUT_DIR back to G:\\HRG_WA\\MEMS_md\\document\\tb\\results\\gate_greal\\"
echo "========================================================================"
