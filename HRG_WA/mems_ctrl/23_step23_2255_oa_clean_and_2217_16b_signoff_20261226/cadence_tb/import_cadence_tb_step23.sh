#!/usr/bin/env bash
set -euo pipefail
# Step-23 Visual Cadence OA Testbench Importer & Live OCEAN Smoke Verifier (mypipe_tb_sch)
# Never modifies golden read-only libraries (mypipe2255, mypipe2217, LTC2255_pipeline, LTC2217a).
DRY_RUN="${DRY_RUN:-1}"
MYPIPE_DIR="${MYPIPE_DIR:-/mnt/data/anqi/aq_pipeline/mypipe}"
TB_LIB_DIR="${TB_LIB_DIR:-/home/anqi/workspace/anqi/google/mypipe_tb_sch}"
CDSENV="${CDSENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_cdsenv.sh}"
SPENV="${SPENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_env.sh}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "[STEP23-CTB] DRY_RUN=${DRY_RUN} MYPIPE_DIR=${MYPIPE_DIR} TB_LIB_DIR=${TB_LIB_DIR}"
for f in tb_build_step23_visual_oa.il fix_va_cdf.il reg_va_oa.il va_defs_step23.scs          veriloga/va_xtor_bus_capture_v2.va veriloga/va_2217_bus_capture_v2.va          ocean/smoke_tb_2255_oa_clean_core.ocn ocean/smoke_tb_2217_oa_clean_5m_16b.ocn; do
  [[ -f "${SCRIPT_DIR}/${f}" ]] || { echo "MISSING: ${f}" >&2; exit 2; }
done

if [[ "${DRY_RUN}" != "0" ]]; then
  echo "[STEP23-CTB] Dry-run OK. Re-run with DRY_RUN=0 to build mypipe_tb_sch & run +aps OCEAN smoke."
  exit 0
fi

# Register mypipe_tb_sch in cds.lib if missing (never touches golden lines)
if ! grep -q "DEFINE mypipe_tb_sch" "${MYPIPE_DIR}/cds.lib"; then
  printf '
# --- Step-23 Visual Cadence OA Signoff Testbenches ---
DEFINE mypipe_tb_sch %s
' "${TB_LIB_DIR}" >> "${MYPIPE_DIR}/cds.lib"
fi

# Stage Verilog-A source views
for nm in va_xtor_bus_capture_v2 va_2217_bus_capture_v2; do
  mkdir -p "${TB_LIB_DIR}/${nm}/veriloga"
  cp -f "${SCRIPT_DIR}/veriloga/${nm}.va" "${TB_LIB_DIR}/${nm}/veriloga/veriloga.va"
  printf -- '-- Master.tag File, Rev:1.0
veriloga.va
' > "${TB_LIB_DIR}/${nm}/veriloga/master.tag"
done

# shellcheck disable=SC1090
source "${CDSENV}"
# shellcheck disable=SC1090
source "${SPENV}"
cd "${MYPIPE_DIR}"

virtuoso -nograph -replay "${SCRIPT_DIR}/tb_build_step23_visual_oa.il" -log "${SCRIPT_DIR}/build_visual_oa.log"
virtuoso -nograph -replay "${SCRIPT_DIR}/fix_va_cdf.il"               -log "${SCRIPT_DIR}/fix_va_cdf.log"
virtuoso -nograph -replay "${SCRIPT_DIR}/reg_va_oa.il"                -log "${SCRIPT_DIR}/reg_va_oa.log"

ocean -nograph < "${SCRIPT_DIR}/ocean/smoke_tb_2255_oa_clean_core.ocn"   > "${SCRIPT_DIR}/smoke_2255.log" 2>&1
ocean -nograph < "${SCRIPT_DIR}/ocean/smoke_tb_2217_oa_clean_5m_16b.ocn" > "${SCRIPT_DIR}/smoke_2217.log" 2>&1

echo "[STEP23-CTB] DONE! Check smoke_2255.log & smoke_2217.log (0 errors / 0 SPECTRE-17237 / 0 SOA)."
