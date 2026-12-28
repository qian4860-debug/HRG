#!/bin/bash
# Item 5 Cadence Visual TB One-Click Importer (OA Visual Schematic + PEX/S6 OCEAN)
set -euo pipefail
source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh
WORK="${1:-/home/anqi/workspace/anqi/google/oa_fullchip_work}"
PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$WORK" && cd "$WORK"
cat > build_item5_tb.il <<EOF
load("${PKG_DIR}/cadence_tb/tb_build_item5_oa.il")
item5_build_s6_visual_tb("mypipe_tb_sch")
exit()
EOF
ocean -nograph < build_item5_tb.il > import_item5_tb.log 2>&1
grep -E "ITEM5-OA-TB|schCheck" import_item5_tb.log || true
