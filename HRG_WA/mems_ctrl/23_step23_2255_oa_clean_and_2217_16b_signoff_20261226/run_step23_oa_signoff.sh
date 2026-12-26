#!/usr/bin/env bash
set -euo pipefail
# Step-23 Turn-Key Pure-OA Signoff Runner (mypipe2255_v1 + mypipe2217_b1 + mypipe_tb_sch)
# Default DRY_RUN=1 APPLY_OA=0 (zero OA mutation unless explicitly enabled).
# Golden libraries (mypipe2255, mypipe2217, LTC2255_pipeline, LTC2217a) are NEVER modified.
DRY_RUN="${DRY_RUN:-1}"
APPLY_OA="${APPLY_OA:-0}"
BATCH="${BATCH:-0}"
MYPIPE_DIR="${MYPIPE_DIR:-/mnt/data/anqi/aq_pipeline/mypipe}"
WORK_DIR="${WORK_DIR:-/home/anqi/workspace/anqi/google/step23_work}"
CDSENV="${CDSENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_cdsenv.sh}"
SPENV="${SPENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_env.sh}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "[STEP23] BATCH=${BATCH} DRY_RUN=${DRY_RUN} APPLY_OA=${APPLY_OA}"

case "${BATCH}" in
  0)
    python3 "${SCRIPT_DIR}/verify_step23_local.py" --kit-dir "${SCRIPT_DIR}"
    python3 "${SCRIPT_DIR}/build_2217_oa_sch.py"
    echo "[STEP23] Batch 0 preflight PASS."
    ;;
  OA_2255)
    [[ "${DRY_RUN}" == "0" && "${APPLY_OA}" == "1" ]] || { echo "Set DRY_RUN=0 APPLY_OA=1 for OA_2255"; exit 2; }
    source "${CDSENV}"
    cd "${MYPIPE_DIR}"
    virtuoso -nograph -replay "${SCRIPT_DIR}/fix_2255_oa_wired.il" -log "${WORK_DIR}/oa_2255_wired.log"
    ocean -nograph < "${SCRIPT_DIR}/export_2255_oa.ocn" > "${WORK_DIR}/export_2255_oa.log" 2>&1
    echo "[STEP23] mypipe2255_v1 pure-OA wiring & export complete."
    ;;
  OA_2217)
    [[ "${DRY_RUN}" == "0" && "${APPLY_OA}" == "1" ]] || { echo "Set DRY_RUN=0 APPLY_OA=1 for OA_2217"; exit 2; }
    source "${CDSENV}"
    python3 "${SCRIPT_DIR}/build_2217_oa_sch.py"
    cd "${MYPIPE_DIR}"
    virtuoso -nograph -replay "${WORK_DIR}/pipe2217_16b/build_2217_oa.il" -log "${WORK_DIR}/oa_2217_build.log"
    ocean -nograph < "${SCRIPT_DIR}/export_2217_oa.ocn" > "${WORK_DIR}/export_2217_oa.log" 2>&1
    echo "[STEP23] mypipe2217_b1 44-cell pure-OA build & export complete."
    ;;
  TB_IMPORT)
    DRY_RUN="${DRY_RUN}" bash "${SCRIPT_DIR}/cadence_tb/import_cadence_tb_step23.sh"
    ;;
  AUDIT)
    python3 "${SCRIPT_DIR}/audit_step23_dual_oa.py" --audit-json "${WORK_DIR}/step23_master_live_audit.json"
    ;;
  *)
    echo "Usage: BATCH={0|OA_2255|OA_2217|TB_IMPORT|AUDIT} DRY_RUN={1|0} APPLY_OA={0|1} bash $0" >&2
    exit 1
    ;;
esac
