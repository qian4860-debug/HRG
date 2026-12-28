#!/bin/bash
# Item 4 Cadence Visual TB One-Click Importer (OA PCell Layouts + Visual Schematic)
set -euo pipefail
source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh
WORK="${1:-/home/anqi/workspace/anqi/google/oa_fullchip_work}"
PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$WORK" && cd "$WORK"
ocean -nograph < "${PKG_DIR}/build_item4_oa_layouts.il" > import_item4_lay.log 2>&1
cat > build_item4_tb.il <<EOF
load("${PKG_DIR}/cadence_tb/tb_build_item4_oa.il")
item4_build_layout_visual_tb("mypipe_tb_sch")
exit()
EOF
ocean -nograph < build_item4_tb.il > import_item4_tb.log 2>&1
grep -E "ITEM4-LAY|ITEM4-OA-TB|schCheck" import_item4_lay.log import_item4_tb.log || true
