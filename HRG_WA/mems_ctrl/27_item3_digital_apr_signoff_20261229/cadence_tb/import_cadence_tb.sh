#!/bin/bash
# Item 3 Cadence Visual TB One-Click Importer (strmin GDS + OA Visual Schematic)
set -euo pipefail
source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh
WORK="${1:-/home/anqi/workspace/anqi/google/oa_fullchip_work}"
PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$WORK" && cd "$WORK"
cat > build_item3_tb.il <<EOF
load("${PKG_DIR}/cadence_tb/tb_build_item3_oa.il")
item3_build_apr_visual_tb("mypipe_tb_sch")
exit()
EOF
ocean -nograph < build_item3_tb.il > import_item3_tb.log 2>&1
grep -E "ITEM3-OA-TB|schCheck" import_item3_tb.log || true
