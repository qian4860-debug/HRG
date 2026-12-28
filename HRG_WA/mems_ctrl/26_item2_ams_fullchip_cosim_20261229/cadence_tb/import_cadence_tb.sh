#!/bin/bash
# Item 2 Cadence Visual TB One-Click Importer (OA Schematic + Xcelium AMS Runner)
set -euo pipefail
source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh
WORK="${1:-/home/anqi/workspace/anqi/google/oa_fullchip_work}"
PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$WORK" && cd "$WORK"
cat > build_item2_tb.il <<EOF
load("${PKG_DIR}/cadence_tb/tb_build_item2_oa.il")
item2_build_ams_visual_tb("mypipe_tb_sch")
exit()
EOF
ocean -nograph < build_item2_tb.il > import_item2_tb.log 2>&1
grep -E "ITEM2-OA-TB|schCheck" import_item2_tb.log || true
