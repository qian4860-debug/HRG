#!/usr/bin/env bash
# Step-24 Turnkey Runner: mypipe2217_b1 46-Cell Pure-OA Rebuild, Zero-Patch Export,
# Full 20-Bench Signoff Suite (0 err / 0 SPECTRE-17237 / 0 SOA) & Visual OA TB Smoke.
# Default DRY_RUN=1 (read-only preflight); set DRY_RUN=0 BATCH=ALL to execute on server.
set -euo pipefail

DRY_RUN="${DRY_RUN:-1}"
BATCH="${BATCH:-0}"
SPECTRE_MT="${SPECTRE_MT:-6}"
KIT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${WORK_DIR:-/home/anqi/workspace/anqi/google/step24_work}"
MYPIPE_DIR="${MYPIPE_DIR:-/mnt/data/anqi/aq_pipeline/mypipe}"
CDS_ENV="${CDS_ENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_cdsenv.sh}"
SPC_ENV="${SPC_ENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_env.sh}"

echo "[STEP24] DRY_RUN=${DRY_RUN} BATCH=${BATCH} KIT_DIR=${KIT_DIR} WORK_DIR=${WORK_DIR}"

# Batch 0: Preflight syntax + 46-cell SKILL builder dry-run (zero OA writes)
python3 -m py_compile "${KIT_DIR}/build_2217_oa_sch.py" "${KIT_DIR}/audit_step24_2217_oa.py" "${KIT_DIR}/verify_step24_local.py"
mkdir -p "${WORK_DIR}/ckt"
cp -p "${KIT_DIR}"/ckt_*.scs "${WORK_DIR}/ckt/"
python3 "${KIT_DIR}/build_2217_oa_sch.py" --ckt-dir "${WORK_DIR}/ckt" --out-il "${WORK_DIR}/build_2217_oa_s24.il"
echo "[STEP24] Batch-0 preflight PASS (46-cell SKILL generated, zero OA writes)."

if [[ "${DRY_RUN}" != "0" ]]; then
  echo "[STEP24] DRY_RUN=1 active -> stopping cleanly. Re-run with DRY_RUN=0 BATCH=OA|SIM|TB_IMPORT|ALL."
  exit 0
fi

# Batch OA: Rebuild 46 Pure-OA cells in mypipe2217_b1 & export zero-patch netlist
if [[ "${BATCH}" == "OA" || "${BATCH}" == "ALL" ]]; then
  source "${CDS_ENV}"
  cd "${MYPIPE_DIR}"
  virtuoso -nograph -replay "${WORK_DIR}/build_2217_oa_s24.il" -log "${WORK_DIR}/build_2217_oa_s24.log"
  ocean -nograph < "${KIT_DIR}/export_2217_oa.ocn" > "${WORK_DIR}/export_2217_oa_s24.log" 2>&1
  echo "[STEP24] Pure-OA 46-cell rebuild & OCEAN netlist export complete."
fi

# Batch TB_IMPORT: Update mypipe_tb_sch visual OA schematics (7/7) & run 3 live IC618 OCEAN smokes
if [[ "${BATCH}" == "TB_IMPORT" || "${BATCH}" == "ALL" ]]; then
  DRY_RUN=0 bash "${KIT_DIR}/cadence_tb/import_cadence_tb_step24.sh"
fi

# Batch SIM: Run all 20 Pure-OA signoff benches (if suite_oa24 generated)
if [[ "${BATCH}" == "SIM" || "${BATCH}" == "ALL" ]]; then
  source "${SPC_ENV}"
  if [[ -f "${WORK_DIR}/suite_oa24/run_all_20_final.sh" ]]; then
    bash "${WORK_DIR}/suite_oa24/run_all_20_final.sh"
  else
    echo "[STEP24] Run bench generator or copy suite_oa24 before BATCH=SIM." >&2
    exit 1
  fi
fi

# Batch AUDIT: Run strict zero-relaxation auditor
if [[ "${BATCH}" == "AUDIT" || "${BATCH}" == "ALL" ]]; then
  if [[ -f "${WORK_DIR}/step24_2217_live_audit.json" ]]; then
    python3 "${KIT_DIR}/audit_step24_2217_oa.py" --audit-json "${WORK_DIR}/step24_2217_live_audit.json"
  fi
fi
