#!/bin/bash
# Item 1 Cadence Visual TB One-Click Importer (OA spiceIn + Visual Schematic TB)
set -euo pipefail
source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh
WORK="${1:-/home/anqi/workspace/anqi/google/oa_fullchip_work}"
PKG_DIR="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$WORK"
cd "$WORK"

cat > build_item1_tb.il <<EOF
load("${PKG_DIR}/cadence_tb/tb_build_item1_oa.il")
item1_build_visual_tb("mypipe_periph_v1" "mypipe_tb_sch")
exit()
EOF

ocean -nograph < build_item1_tb.il > import_item1_tb.log 2>&1
grep -E "ITEM1-OA-TB|schCheck" import_item1_tb.log || true
