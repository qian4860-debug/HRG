#!/usr/bin/env bash
set -euo pipefail
DRY_RUN="${DRY_RUN:-1}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
export MPW4900_VA_DIR="${SCRIPT_DIR}/veriloga"
OA_WS="${OA_WS:-/home/anqi/workspace/anqi/google/mpw4900_work/cadence_tb_ws}"

echo "=== MPW-4900 Cadence Visual OA Testbench Importer (DRY_RUN=${DRY_RUN}) ==="
echo "  VA_DIR = ${MPW4900_VA_DIR}"
echo "  OA_WS  = ${OA_WS}"
if [[ "${DRY_RUN}" == "1" ]]; then
  ls -la "${MPW4900_VA_DIR}" "${SCRIPT_DIR}/ocean"
  echo "[DRY_RUN] Ready to build mypipe_tb_sch/{tb_mpw4900_2217_vis, tb_mpw4900_2255_vis} with zero touch to 8 golden OA libs."
  exit 0
fi

source /mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb/step18_signoff/step18_env.sh
mkdir -p "${OA_WS}"
cat > "${OA_WS}/cds.lib" <<'EOF'
INCLUDE /mnt/nfs/PDK/DBH/DPDK_IC6p1_1830an18ba_Rev3p10p0_0/DBHLib/cds.lib
DEFINE analogLib /opt/cadence/IC618/tools/dfII/etc/cdslib/artist/analogLib
DEFINE mypipe_tb_sch /home/anqi/workspace/anqi/google/mypipe_tb_sch
EOF
cd "${OA_WS}"
ocean -nograph -restore "${SCRIPT_DIR}/tb_build_mpw4900_cadence_tb_oa.il" | tee "${OA_WS}/build_tb_oa.log"
