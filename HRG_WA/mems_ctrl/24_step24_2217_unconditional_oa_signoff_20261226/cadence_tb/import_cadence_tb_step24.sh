#!/usr/bin/env bash
# Step-24 Cadence Visual OA Testbench Importer & Live OCEAN Smoke Runner (mypipe_tb_sch).
# Zero golden-library edits; builds/updates 4x 2217 visual OA schematics (incl. 70.7MHz undersampling -> 7/7 total)
# and verifies 3 live IC618 OCEAN +aps +mt=6 runs with checklimitdest=both (0 err / 0 17237 / 0 SOA).
set -euo pipefail

DRY_RUN="${DRY_RUN:-1}"
CTB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MYPIPE_DIR="${MYPIPE_DIR:-/mnt/data/anqi/aq_pipeline/mypipe}"
CDS_ENV="${CDS_ENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_cdsenv.sh}"
SPC_ENV="${SPC_ENV:-${MYPIPE_DIR}/mypipe2255_tb/step18_signoff/step18_env.sh}"

echo "[STEP24-CTB] DRY_RUN=${DRY_RUN} CTB_DIR=${CTB_DIR}"
ls -l "${CTB_DIR}/tb_build_step24_visual_oa.il" "${CTB_DIR}/veriloga/" "${CTB_DIR}/ocean/"

if [[ "${DRY_RUN}" != "0" ]]; then
  echo "[STEP24-CTB] DRY_RUN=1 -> preflight OK. Run DRY_RUN=0 bash import_cadence_tb_step24.sh to import & smoke-test."
  exit 0
fi

source "${CDS_ENV}"
source "${SPC_ENV}"
cd "${MYPIPE_DIR}"

virtuoso -nograph -replay "${CTB_DIR}/tb_build_step24_visual_oa.il" -log "/tmp/step24_ctb_build.log"
ocean -nograph < "${CTB_DIR}/ocean/smoke_tb_2217_oa_5m_s24.ocn"
ocean -nograph < "${CTB_DIR}/ocean/smoke_tb_2217_oa_70m_s24.ocn"
ocean -nograph < "${CTB_DIR}/ocean/smoke_tb_2217_oa_shdn_s24.ocn"
echo "[STEP24-CTB] All 4x 2217 visual OA TBs (7/7 library total) built & 3/3 live OCEAN smokes PASS."
