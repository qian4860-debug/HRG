#!/bin/bash
# import_cadence_tb.sh -- Turnkey Cadence Virtuoso OA Visual Testbench & Verilog-A Importer (Step-22)
#
# Registers writable OA testbench library `mypipe_tb_sch` in cds.lib (NEVER touches golden/DUT libs),
# imports 6 Verilog-A cells (veriloga + symbol + CDF), 5 Spectre stop-view symbols
# (SAR11_FULL_180_V9, BANBA_SUB1V_REF_180_V9, CLK_GEN_NONOV_180_V4, PELGROM_VOS_UNIT, ctb_node_tap),
# 3 descendable hierarchical schematics (PKG_RAIL_180, LTC2255_FIG9_REF_BYP, BYPASS_R18_2_180),
# and 11 visually-wired Virtuoso OA testbench schematics (7x mypipe2255_v1 + 4x mypipe2217_b1).
#
# Optional: IMPORT_SPICEIN=1 also runs Cadence `spiceIn` to import transistor-level schematics of
# SAR11_FULL_180_V9, BANBA_SUB1V_REF_180_V9, and CLK_GEN_NONOV_180_V4 into `mypipe_step22_xtor_sch`.
#
# Safe defaults: DRY_RUN=1 IMPORT_SPICEIN=0
set -euo pipefail

CTB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STEP22_DIR="$(cd "${CTB_DIR}/.." && pwd)"
PIPE_ROOT="${PIPE_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
AQ_ROOT="${AQ_ROOT:-$(cd "${PIPE_ROOT}/.." && pwd)}"
TB_RUN="${TB_RUN:-${PIPE_ROOT}/document/tb/tb_run.sh}"
STEP18_DIR="${STEP18_DIR:-${PIPE_ROOT}/mypipe2255_tb/step18_signoff}"
OUT_RES="${OUT_RES:-${PIPE_ROOT}/mypipe2255_tb/results/step22_signoff}"

CADENCE_TB_LIB="${CADENCE_TB_LIB:-mypipe_tb_sch}"
CADENCE_TB_PATH="${CADENCE_TB_PATH:-${PIPE_ROOT}/${CADENCE_TB_LIB}}"
DUT_2255_LIB="${DUT_2255_LIB:-mypipe2255_v1}"
DUT_2217_LIB="${DUT_2217_LIB:-mypipe2217_b1}"
DRY_RUN="${DRY_RUN:-1}"
IMPORT_SPICEIN="${IMPORT_SPICEIN:-0}"
XTOR_SCH_LIB="${XTOR_SCH_LIB:-mypipe_step22_xtor_sch}"

if [ -f "${STEP18_DIR}/step18_env.sh" ]; then
  # shellcheck disable=SC1091
  source "${STEP18_DIR}/step18_env.sh"
fi

case "${CADENCE_TB_LIB}" in
  mypipe2255|mypipe2255_v1|mypipe2255_ALIB|mypipe2255_DLIB|\
  mypipe2217|mypipe2217_b1|mypipe2217_ALIB|mypipe2217_DLIB|\
  LTC2255|LTC2217|1830an18ba|analogLib|basic)
    echo "ERROR: Refusing to use protected library name CADENCE_TB_LIB=${CADENCE_TB_LIB}" >&2
    exit 2
    ;;
esac

mkdir -p "${OUT_RES}"
echo "=== [Cadence TB Import Step-22] LIB=${CADENCE_TB_LIB} PATH=${CADENCE_TB_PATH} DRY_RUN=${DRY_RUN} SPICEIN=${IMPORT_SPICEIN} ==="

ensure_cds_define() {
  local cds_file="$1"
  local lib_name="$2"
  local rel_path="$3"
  if [ ! -f "${cds_file}" ]; then
    return 0
  fi
  if grep -qE "^[[:space:]]*DEFINE[[:space:]]+${lib_name}[[:space:]]+" "${cds_file}"; then
    echo "  [cds.lib] ${lib_name} already registered in ${cds_file}"
  else
    if [ "${DRY_RUN}" = "1" ]; then
      echo "  [DRY_RUN=1] Would append: DEFINE ${lib_name} ${rel_path} -> ${cds_file}"
    else
      cp -p "${cds_file}" "${cds_file}.bak_step22_ctb"
      printf "\n# --- Visual Cadence OA Testbench Library (Step-22) ---\nDEFINE %s %s\n" "${lib_name}" "${rel_path}" >> "${cds_file}"
      echo "  [cds.lib] Appended DEFINE ${lib_name} ${rel_path} -> ${cds_file}"
    fi
  fi
}

ensure_cds_define "${PIPE_ROOT}/cds.lib" "${CADENCE_TB_LIB}" "./${CADENCE_TB_LIB}"
ensure_cds_define "${AQ_ROOT}/cds.lib"   "${CADENCE_TB_LIB}" "./mypipe/${CADENCE_TB_LIB}"

if [ "${DRY_RUN}" = "1" ]; then
  echo "[DRY_RUN=1] Verifying self-contained Verilog-A & Step-22 subcircuit assets..."
  for va in va_clk_stim_v4 va_sar11_backend_v3 va_xtor_bus_capture_v2 va_adc_capture_v3 va_cmfb_ideal_v4 va_hrg_piezo_afe_src_v3; do
    test -f "${CTB_DIR}/veriloga/${va}.va" && echo "  OK VA: ${va}.va"
  done
  for scs in "${STEP22_DIR}/ckt_sar11_full_180_v9.scs" "${CTB_DIR}/subckts/ckt_bandgap_sub1v_180_v9.scs" "${CTB_DIR}/subckts/ckt_clk_gen_nonov_180_v4.scs"; do
    test -f "${scs}" && echo "  OK SUBCKT: $(basename "${scs}")"
  done
  echo "[DRY_RUN=1] Zero OA mutations performed. Run with DRY_RUN=0 to build ${CADENCE_TB_LIB} (11 visual TBs) in Virtuoso."
  exit 0
fi

CADENCE_TB_LIB="${CADENCE_TB_LIB}" \
CADENCE_TB_PATH="${CADENCE_TB_PATH}" \
CADENCE_VA_DIR="${CTB_DIR}/veriloga" \
DUT_2255_LIB="${DUT_2255_LIB}" \
DUT_2217_LIB="${DUT_2217_LIB}" \
DRY_RUN=0 \
TB_LIB="${CADENCE_TB_LIB}" \
  bash "${TB_RUN}" "${CTB_DIR}/tb_build_cadence_tb_oa.il" "BUILD_CADENCE_TB_DONE" 1200 "${OUT_RES}/log_build_cadence_tb_oa.txt"

tail -n 30 "${OUT_RES}/log_build_cadence_tb_oa.txt" || true

if [ "${IMPORT_SPICEIN}" = "1" ]; then
  ensure_cds_define "${PIPE_ROOT}/cds.lib" "${XTOR_SCH_LIB}" "./${XTOR_SCH_LIB}"
  ensure_cds_define "${AQ_ROOT}/cds.lib"   "${XTOR_SCH_LIB}" "./mypipe/${XTOR_SCH_LIB}"
  mkdir -p "${PIPE_ROOT}/${XTOR_SCH_LIB}"
  for item in \
    "sar11_v9:${STEP22_DIR}/ckt_sar11_full_180_v9.scs" \
    "banba_v9:${CTB_DIR}/subckts/ckt_bandgap_sub1v_180_v9.scs" \
    "clk_gen_v4:${CTB_DIR}/subckts/ckt_clk_gen_nonov_180_v4.scs"
  do
    tag="${item%%:*}"
    scs_src="${item#*:}"
    pfile="${OUT_RES}/spicein_${tag}.params"
    cat > "${pfile}" <<EOF
spiceInParams = list(nil
  'language        "SPECTRE"
  'netlistFile     "${scs_src}"
  'outputLib       "${XTOR_SCH_LIB}"
  'refLibList      "1830an18ba analogLib basic"
  'devMapFile      "${CTB_DIR}/subckts/spicein_dbh1830.devmap"
  'conn2sch        t
  'schematicView   "schematic"
  'symbolView      "symbol"
  'logFile         "${OUT_RES}/log_spicein_${tag}.txt"
)
EOF
    echo "[SPICEIN] Importing ${tag} -> ${XTOR_SCH_LIB}..."
    (cd "${PIPE_ROOT}" && spiceIn -param "${pfile}" > "${OUT_RES}/stdout_spicein_${tag}.txt" 2>&1 || true)
  done
  echo "[SPICEIN] Completed optional transistor-level schematic import into ${XTOR_SCH_LIB}."
fi

echo "[CADENCE TB IMPORT DONE] Open Virtuoso Library Manager -> ${CADENCE_TB_LIB} to inspect all 11 visual testbench schematics!"
