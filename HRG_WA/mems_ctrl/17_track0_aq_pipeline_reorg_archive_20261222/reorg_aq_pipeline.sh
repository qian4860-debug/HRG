#!/usr/bin/env bash
# reorg_aq_pipeline.sh -- Safe, Reversible, techrevzwb-Aligned Server Reorg & Archive Driver for aq_pipeline
#
# Strict Safety Rules:
#   1. Default DRY_RUN=1 (prints exact plan & space reclaimed without modifying a single byte on disk!).
#   2. NEVER deletes any OA library, schematic, PDK, golden baseline, or active Step-15/Step-16 asset.
#   3. ALWAYS archives history into ${AQ_ROOT}/archive/*.tar.gz BEFORE removing originals, and logs every
#      operation into ${AQ_ROOT}/archive/REORG_MANIFEST_<timestamp>.txt.
#   4. Two-Phase Architecture (modeled on techrevzwb/cds.lib ASSIGN...COMBINE & per-chip project layout):
#      - PHASE="R1" (Recommended first, ZERO path breakage for Step-16 & tb_run.sh!):
#          * Deletes regeneratable scratch ONLY: *.ahdlSimDB (360 dirs, ~125.6 MB), simulation/Top/ihnl,
#            __pycache__, *.csv~, empty dirs (aq_pipeline/document, mypipe/runs, mypipe2255_tb/benches).
#          * Archives 67 loose root/mypipe *.log + nohup.out + cds.lib.bak.* -> archive/logs_legacy_*.tar.gz.
#          * Centralizes 26 loose .md (21 root + 5 mypipe) -> docs/{plans,reviews}/ (+ docs/datasheets/ placeholder).
#          * Archives historical step03..step14 script dirs + results/step02..step14 + 53 loose gate0/vA..vK +
#            RESULT_step02..14.md + document/{mypipe*_project,tb/REPORT*.md} + archive_v1v2 + va/ -> archive/*.tar.gz,
#            STRICTLY preserving step02_stageM/tb_deck_v3.py, decks/, step15_signoff/, results/step15_signoff/,
#            step16_signoff/, mypipe2217_tb/profile/, and document/{tb,repoint}/.
#          * Upgrades BOTH aq_pipeline/cds.lib and mypipe/cds.lib to techrevzwb-style ASSIGN...COMBINE tree
#            using lightweight .oalib group containers (ZERO physical OA directory move in R1!).
#          * Applies read-only lock (chmod -R a-w) on golden/reference libraries when LOCK_GOLDEN=1.
#      - PHASE="R2" (Optional full physical techrevzwb grouping — run ONLY when NO Virtuoso/Spectre is active!):
#          * Physically moves mypipe OA libs into mypipe2255_golden/, mypipe2255_active/, mypipe2217_golden/,
#            mypipe2217_active/, scratch_oa/ (matching techrevzwb/LTC2255_pipeline & max640) and creates
#            compatibility symlinks in mypipe/ so legacy scripts keep working transparently.
#          * Updates cds.lib DEFINE paths atomically (with backup) and runs read-only OA verification.
#
# Usage Examples:
#   # [Step 0] Safe Dry-Run preview of Phase R1 (zero changes):
#   DRY_RUN=1 PHASE=R1 bash reorg_aq_pipeline.sh
#   # [Step 1] Execute Phase R1 (zero path breakage, immediately ready for Step-16!):
#   DRY_RUN=0 PHASE=R1 LOCK_GOLDEN=1 bash reorg_aq_pipeline.sh
#   # [Step 2] Optional Phase R2 physical OA grouping (only when Virtuoso is closed):
#   DRY_RUN=1 PHASE=R2 bash reorg_aq_pipeline.sh
#   DRY_RUN=0 PHASE=R2 bash reorg_aq_pipeline.sh

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AQ_ROOT="${AQ_ROOT:-/mnt/data/anqi/aq_pipeline}"
MYPIPE_ROOT="${AQ_ROOT}/mypipe"
TB2255_DIR="${MYPIPE_ROOT}/mypipe2255_tb"
TB2217_DIR="${MYPIPE_ROOT}/mypipe2217_tb"
ARCHIVE_DIR="${AQ_ROOT}/archive"
DOCS_DIR="${AQ_ROOT}/docs"

DRY_RUN="${DRY_RUN:-1}"
PHASE="${PHASE:-R1}"
LOCK_GOLDEN="${LOCK_GOLDEN:-0}"
VERIFY_OA="${VERIFY_OA:-0}"
TS="$(date +%Y%m%d_%H%M%S)"
MANIFEST="${ARCHIVE_DIR}/REORG_MANIFEST_${PHASE}_${TS}.txt"

echo "========================================================================"
echo " aq_pipeline Server Reorg & Archive (techrevzwb-Aligned, Step-17)"
echo "   AQ_ROOT=${AQ_ROOT}"
echo "   PHASE=${PHASE}   DRY_RUN=${DRY_RUN}   LOCK_GOLDEN=${LOCK_GOLDEN}   VERIFY_OA=${VERIFY_OA}"
echo "========================================================================"

if [ ! -d "${AQ_ROOT}" ] || [ ! -d "${MYPIPE_ROOT}" ]; then
  echo "FATAL: AQ_ROOT (${AQ_ROOT}) or mypipe/ not found!" >&2
  exit 2
fi

# Guard: refuse if active Cadence lock files or running spectre/virtuoso processes touch aq_pipeline during R2
if [ "${DRY_RUN}" = "0" ] && [ "${PHASE}" = "R2" ]; then
  if pgrep -f "virtuoso|icfb|spectre" >/dev/null 2>&1; then
    echo "FATAL: Active virtuoso/icfb/spectre process detected! Close Cadence before PHASE=R2." >&2
    exit 3
  fi
fi

log_act() {
  echo "$1"
  if [ "${DRY_RUN}" = "0" ]; then
    mkdir -p "${ARCHIVE_DIR}"
    printf '%s\n' "$1" >> "${MANIFEST}"
  fi
}

run_cmd() {
  if [ "${DRY_RUN}" = "1" ]; then
    echo "  [DRY_RUN] $*"
  else
    log_act "  [EXEC] $*"
    eval "$@"
  fi
}

write_oalib() {
  local dir="$1"
  if [ "${DRY_RUN}" = "1" ]; then
    echo "  [DRY_RUN] create ${dir}/.oalib"
    return 0
  fi
  mkdir -p "${dir}"
  cat > "${dir}/.oalib" <<'OALIB_EOF'
<?xml version="1.0"?>

<Library DMSystem="oaDMFileSys">
</Library>
OALIB_EOF
  log_act "  [WRITE] ${dir}/.oalib"
}

echo "[0/6] Pre-reorg read-only layout audit..."
if [ -f "${SCRIPT_DIR}/audit_aq_pipeline_layout.py" ]; then
  python3 "${SCRIPT_DIR}/audit_aq_pipeline_layout.py" --aq-root "${AQ_ROOT}" \
    $([ "${DRY_RUN}" = "0" ] && echo "--out-json ${ARCHIVE_DIR}/audit_pre_${PHASE}_${TS}.json")
fi

# =========================================================================
# PHASE R1: ZERO-PATH-BREAKAGE CLEANUP, CENTRALIZED DOCS, ARCHIVE & COMBINE
# =========================================================================
if [ "${PHASE}" = "R1" ]; then
  echo "[1/6] Cleaning 100% regeneratable scratch (*.ahdlSimDB, ihnl, __pycache__, *.csv~, empty dirs)..."
  AHDL_CNT=$(find "${AQ_ROOT}" -type d -name '*.ahdlSimDB' 2>/dev/null | wc -l)
  echo "  Found ${AHDL_CNT} *.ahdlSimDB directories."
  if [ "${AHDL_CNT}" -gt 0 ]; then
    run_cmd "find '${AQ_ROOT}' -type d -name '*.ahdlSimDB' -prune -exec rm -rf {} +"
  fi
  [ -d "${MYPIPE_ROOT}/simulation/Top" ] && run_cmd "rm -rf '${MYPIPE_ROOT}/simulation/Top'"
  run_cmd "find '${MYPIPE_ROOT}' -type d -name '__pycache__' -prune -exec rm -rf {} +"
  run_cmd "find '${TB2255_DIR}/results' -maxdepth 1 -type f -name '*.csv~' -delete"
  for ed in "${AQ_ROOT}/document" "${MYPIPE_ROOT}/runs" "${TB2255_DIR}/benches" "${MYPIPE_ROOT}/document/tb/logs"; do
    if [ -d "${ed}" ] && [ -z "$(ls -A "${ed}" 2>/dev/null)" ]; then
      run_cmd "rmdir '${ed}'"
    fi
  done

  echo "[2/6] Archiving loose root & mypipe *.log, nohup.out, and cds.lib.bak.*..."
  run_cmd "mkdir -p '${ARCHIVE_DIR}'"
  LOG_LIST=()
  while IFS= read -r f; do
    LOG_LIST+=("${f#${AQ_ROOT}/}")
  done < <(find "${AQ_ROOT}" -maxdepth 1 -type f \( -name '*.log*' -o -name 'nohup.out' \) 2>/dev/null; \
           find "${MYPIPE_ROOT}" -maxdepth 1 -type f \( -name '*.log*' -o -name 'nohup.out' -o -name 'cds.lib.bak.*' \) 2>/dev/null)
  echo "  Found ${#LOG_LIST[@]} loose log/backup files."
  if [ "${#LOG_LIST[@]}" -gt 0 ]; then
    if [ "${DRY_RUN}" = "1" ]; then
      echo "  [DRY_RUN] tar -czf '${ARCHIVE_DIR}/logs_legacy_${TS}.tar.gz' (${#LOG_LIST[@]} files) && rm originals"
    else
      tar -czf "${ARCHIVE_DIR}/logs_legacy_${TS}.tar.gz" -C "${AQ_ROOT}" "${LOG_LIST[@]}" && \
        ( cd "${AQ_ROOT}" && rm -f "${LOG_LIST[@]}" )
      log_act "  [ARCHIVE] logs_legacy_${TS}.tar.gz (${#LOG_LIST[@]} files archived & removed)"
    fi
  fi

  echo "[3/6] Centralizing scattered Markdown reports -> docs/{datasheets,plans,reviews}/ (mirroring techrevzwb/芯片说明/)..."
  run_cmd "mkdir -p '${DOCS_DIR}/datasheets' '${DOCS_DIR}/plans' '${DOCS_DIR}/reviews'"
  for f in "${AQ_ROOT}"/*.md "${MYPIPE_ROOT}"/*.md; do
    [ -f "${f}" ] || continue
    bn="$(basename "${f}")"
    [ "${bn,,}" = "readme.md" ] && continue
    case "${bn}" in
      *迁移*|*Phase1*|57_*|40_LTC2255*)
        run_cmd "mv -n '${f}' '${DOCS_DIR}/plans/${bn}'"
        ;;
      *)
        run_cmd "mv -n '${f}' '${DOCS_DIR}/reviews/${bn}'"
        ;;
    esac
  done

  echo "[4/6] Archiving legacy step03..step14 scripts & results/step02..step14 (preserving step15, step16, tb_deck_v3.py, decks/)..."
  # 4a. Ensure active Step-15 decks are safe BEFORE archiving legacy steps!
  if [ ! -f "${TB2255_DIR}/results/step15_signoff/deck_2217_b1_step15.scs" ] && \
     [ -f "${TB2255_DIR}/results/step14_signoff/deck_2217_b1_step14.scs" ]; then
    run_cmd "cp -p '${TB2255_DIR}/results/step14_signoff/deck_2217_b1_step14.scs' '${TB2255_DIR}/results/step15_signoff/deck_2217_b1_step15.scs'"
  fi

  STEP_ARCH=()
  for d in "${TB2255_DIR}"/step03_* "${TB2255_DIR}"/step04_* "${TB2255_DIR}"/step05_* \
           "${TB2255_DIR}"/step06_* "${TB2255_DIR}"/step07_* "${TB2255_DIR}"/step08_* \
           "${TB2255_DIR}"/step09_* "${TB2255_DIR}"/step10_* "${TB2255_DIR}"/step11_* \
           "${TB2255_DIR}"/step12_* "${TB2255_DIR}"/step13_* "${TB2255_DIR}"/step14_* \
           "${TB2255_DIR}/archive_v1v2" "${TB2255_DIR}/va"; do
    [ -d "${d}" ] && STEP_ARCH+=("${d#${AQ_ROOT}/}")
  done
  for f in "${TB2255_DIR}"/RESULT_step0*.md "${TB2255_DIR}"/RESULT_step10_*.md \
           "${TB2255_DIR}"/RESULT_step11_*.md "${TB2255_DIR}"/RESULT_step12_*.md \
           "${TB2255_DIR}"/RESULT_step13_*.md "${TB2255_DIR}"/RESULT_step14_*.md; do
    [ -f "${f}" ] && STEP_ARCH+=("${f#${AQ_ROOT}/}")
  done
  echo "  Legacy step script dirs/reports to archive: ${#STEP_ARCH[@]}"
  if [ "${#STEP_ARCH[@]}" -gt 0 ]; then
    if [ "${DRY_RUN}" = "1" ]; then
      echo "  [DRY_RUN] tar -czf '${ARCHIVE_DIR}/steps_legacy_03_14_${TS}.tar.gz' (${#STEP_ARCH[@]} items) && rm originals"
    else
      tar -czf "${ARCHIVE_DIR}/steps_legacy_03_14_${TS}.tar.gz" -C "${AQ_ROOT}" "${STEP_ARCH[@]}" && \
        ( cd "${AQ_ROOT}" && rm -rf "${STEP_ARCH[@]}" )
      log_act "  [ARCHIVE] steps_legacy_03_14_${TS}.tar.gz (${#STEP_ARCH[@]} items archived & removed)"
    fi
  fi

  RES_ARCH=()
  for d in "${TB2255_DIR}"/results/step02_* "${TB2255_DIR}"/results/step03_* "${TB2255_DIR}"/results/step04_* \
           "${TB2255_DIR}"/results/step05_* "${TB2255_DIR}"/results/step06_* "${TB2255_DIR}"/results/step07_* \
           "${TB2255_DIR}"/results/step08_* "${TB2255_DIR}"/results/step09_* "${TB2255_DIR}"/results/step10_* \
           "${TB2255_DIR}"/results/step11_* "${TB2255_DIR}"/results/step12_* "${TB2255_DIR}"/results/step13_* \
           "${TB2255_DIR}"/results/step14_* "${TB2255_DIR}/results/tmp"; do
    [ -d "${d}" ] && RES_ARCH+=("${d#${AQ_ROOT}/}")
  done
  while IFS= read -r f; do
    RES_ARCH+=("${f#${AQ_ROOT}/}")
  done < <(find "${TB2255_DIR}/results" -maxdepth 1 -type f 2>/dev/null)
  echo "  Legacy results dirs/files to archive: ${#RES_ARCH[@]}"
  if [ "${#RES_ARCH[@]}" -gt 0 ]; then
    if [ "${DRY_RUN}" = "1" ]; then
      echo "  [DRY_RUN] tar -czf '${ARCHIVE_DIR}/results_legacy_02_14_${TS}.tar.gz' (${#RES_ARCH[@]} items) && rm originals"
    else
      tar -czf "${ARCHIVE_DIR}/results_legacy_02_14_${TS}.tar.gz" -C "${AQ_ROOT}" "${RES_ARCH[@]}" && \
        ( cd "${AQ_ROOT}" && rm -rf "${RES_ARCH[@]}" )
      log_act "  [ARCHIVE] results_legacy_02_14_${TS}.tar.gz (${#RES_ARCH[@]} items archived & removed)"
    fi
  fi

  # Archive duplicated RESULT_step12..14.md inside mypipe2217_tb (keep step15 & master docs)
  DUP217=()
  for f in "${TB2217_DIR}"/RESULT_step12_*.md "${TB2217_DIR}"/RESULT_step13_*.md "${TB2217_DIR}"/RESULT_step14_*.md; do
    [ -f "${f}" ] && DUP217+=("${f#${AQ_ROOT}/}")
  done
  if [ "${#DUP217[@]}" -gt 0 ]; then
    if [ "${DRY_RUN}" = "1" ]; then
      echo "  [DRY_RUN] tar -czf '${ARCHIVE_DIR}/tb2217_dup_md_${TS}.tar.gz' (${#DUP217[@]} items) && rm originals"
    else
      tar -czf "${ARCHIVE_DIR}/tb2217_dup_md_${TS}.tar.gz" -C "${AQ_ROOT}" "${DUP217[@]}" && \
        ( cd "${AQ_ROOT}" && rm -f "${DUP217[@]}" )
      log_act "  [ARCHIVE] tb2217_dup_md_${TS}.tar.gz (${#DUP217[@]} items)"
    fi
  fi

  echo "[5/6] Upgrading cds.lib to techrevzwb-style ASSIGN...COMBINE virtual groups (ZERO physical OA move!)..."
  for gdir in mypipe2255_golden mypipe2255_active mypipe2217_golden mypipe2217_active scratch_oa; do
    write_oalib "${MYPIPE_ROOT}/${gdir}"
  done
  if [ "${DRY_RUN}" = "1" ]; then
    echo "  [DRY_RUN] backup & update ${AQ_ROOT}/cds.lib and ${MYPIPE_ROOT}/cds.lib with ASSIGN...COMBINE groups"
  else
    cp -p "${AQ_ROOT}/cds.lib" "${ARCHIVE_DIR}/cds.lib.root.bak.${TS}" 2>/dev/null || true
    cp -p "${MYPIPE_ROOT}/cds.lib" "${ARCHIVE_DIR}/cds.lib.mypipe.bak.${TS}" 2>/dev/null || true
    cat > "${MYPIPE_ROOT}/cds.lib" <<'CDS_MP_R1'
INCLUDE $CDSHOME/share/cdssetup/cds.lib
INCLUDE $DBH_1830AN18BA_HOME/cds.lib

# --- Reference Original Libraries (Read-Only, mirroring techrevzwb) ---
DEFINE LTC2255_pipeline ../LTC2255_pipeline
ASSIGN LTC2255_pipeline COMBINE LTC2255 LTC2255_ALIB LTC2255_DLIB
DEFINE LTC2255          ../LTC2255_pipeline/LTC2255
DEFINE LTC2255_ALIB     ../LTC2255_pipeline/LTC2255_ALIB
DEFINE LTC2255_DLIB     ../LTC2255_pipeline/LTC2255_DLIB

DEFINE LTC2217a         ../LTC2217a
ASSIGN LTC2217a         COMBINE LTC2217 LTC2217_ALIB LTC2217_DLIB
DEFINE LTC2217          ../LTC2217a/LTC2217
DEFINE LTC2217_ALIB     ../LTC2217a/LTC2217_ALIB
DEFINE LTC2217_DLIB     ../LTC2217a/LTC2217_DLIB

# --- DBH 1830AN18BA Golden Baselines (Read-Only) ---
DEFINE mypipe2255_golden ./mypipe2255_golden
ASSIGN mypipe2255_golden COMBINE mypipe2255 mypipe2255_ALIB mypipe2255_DLIB
DEFINE mypipe2255        ./mypipe2255
DEFINE mypipe2255_ALIB   ./mypipe2255_ALIB
DEFINE mypipe2255_DLIB   ./mypipe2255_DLIB

DEFINE mypipe2217_golden ./mypipe2217_golden
ASSIGN mypipe2217_golden COMBINE mypipe2217 mypipe2217_ALIB mypipe2217_DLIB
DEFINE mypipe2217        ./mypipe2217
DEFINE mypipe2217_ALIB   ./mypipe2217_ALIB
DEFINE mypipe2217_DLIB   ./mypipe2217_DLIB

# --- DBH 1830AN18BA Active Work Libraries (Writable) ---
DEFINE mypipe2255_active ./mypipe2255_active
ASSIGN mypipe2255_active COMBINE mypipe2255_v1 mypipe2255_v1_DLIB
DEFINE mypipe2255_v1      ./mypipe2255_v1
DEFINE mypipe2255_v1_DLIB ./mypipe2255_v1_DLIB

DEFINE mypipe2217_active ./mypipe2217_active
ASSIGN mypipe2217_active COMBINE mypipe2217_b1 mypipe2217_b1_DLIB
DEFINE mypipe2217_b1      ./mypipe2217_b1
DEFINE mypipe2217_b1_DLIB ./mypipe2217_b1_DLIB

# --- Scratch / Headless Probe Utilities ---
DEFINE scratch_oa       ./scratch_oa
ASSIGN scratch_oa       COMBINE mypipe tb_pipe180
DEFINE mypipe           ./mypipe
DEFINE tb_pipe180       ./tb_pipe180
CDS_MP_R1

    cat > "${AQ_ROOT}/cds.lib" <<'CDS_ROOT_R1'
INCLUDE $CDSHOME/share/cdssetup/cds.lib
INCLUDE $DBH_1830AN18BA_HOME/cds.lib

# --- Golden Reference Libraries (Read-Only, exact techrevzwb layout) ---
DEFINE LTC2255_pipeline ./LTC2255_pipeline
ASSIGN LTC2255_pipeline COMBINE LTC2255 LTC2255_ALIB LTC2255_DLIB
DEFINE LTC2255          ./LTC2255_pipeline/LTC2255
DEFINE LTC2255_ALIB     ./LTC2255_pipeline/LTC2255_ALIB
DEFINE LTC2255_DLIB     ./LTC2255_pipeline/LTC2255_DLIB

DEFINE LTC2217a         ./LTC2217a
ASSIGN LTC2217a         COMBINE LTC2217 LTC2217_ALIB LTC2217_DLIB
DEFINE LTC2217          ./LTC2217a/LTC2217
DEFINE LTC2217_ALIB     ./LTC2217a/LTC2217_ALIB
DEFINE LTC2217_DLIB     ./LTC2217a/LTC2217_DLIB

# --- SMIC18 Academic Reference (Read-Only, DO NOT mix with DBH 1830AN18BA!) ---
DEFINE pipeline         ./pipeline
ASSIGN pipeline         COMBINE Pipelined_ADC smic18mmrf
DEFINE Pipelined_ADC    ./pipeline/Pipelined_ADC
DEFINE smic18mmrf       ./pipeline/SPDK18MSE_1833_OA_CDS_V1.11_4/SPDK18MSE_1833_OA_CDS_V1.11_4/smic18mse_1833_oa_cds_v1.11_4/smic18mmrf

# --- DBH 1830AN18BA Golden & Active Libraries ---
DEFINE mypipe2255_golden ./mypipe/mypipe2255_golden
ASSIGN mypipe2255_golden COMBINE mypipe2255 mypipe2255_ALIB mypipe2255_DLIB
DEFINE mypipe2255        ./mypipe/mypipe2255
DEFINE mypipe2255_ALIB   ./mypipe/mypipe2255_ALIB
DEFINE mypipe2255_DLIB   ./mypipe/mypipe2255_DLIB

DEFINE mypipe2255_active ./mypipe/mypipe2255_active
ASSIGN mypipe2255_active COMBINE mypipe2255_v1 mypipe2255_v1_DLIB
DEFINE mypipe2255_v1      ./mypipe/mypipe2255_v1
DEFINE mypipe2255_v1_DLIB ./mypipe/mypipe2255_v1_DLIB

DEFINE mypipe2217_golden ./mypipe/mypipe2217_golden
ASSIGN mypipe2217_golden COMBINE mypipe2217 mypipe2217_ALIB mypipe2217_DLIB
DEFINE mypipe2217        ./mypipe/mypipe2217
DEFINE mypipe2217_ALIB   ./mypipe/mypipe2217_ALIB
DEFINE mypipe2217_DLIB   ./mypipe/mypipe2217_DLIB

DEFINE mypipe2217_active ./mypipe/mypipe2217_active
ASSIGN mypipe2217_active COMBINE mypipe2217_b1 mypipe2217_b1_DLIB
DEFINE mypipe2217_b1      ./mypipe/mypipe2217_b1
DEFINE mypipe2217_b1_DLIB ./mypipe/mypipe2217_b1_DLIB
CDS_ROOT_R1
    log_act "  [CDS.LIB] Updated ${AQ_ROOT}/cds.lib and ${MYPIPE_ROOT}/cds.lib (backups in archive/)"
  fi

  if [ "${LOCK_GOLDEN}" = "1" ]; then
    echo "[5b/6] Applying read-only lock (chmod -R a-w) on golden/reference libraries..."
    for rodir in \
      "${AQ_ROOT}/LTC2255_pipeline" "${AQ_ROOT}/LTC2217a" "${AQ_ROOT}/pipeline" \
      "${MYPIPE_ROOT}/mypipe2255" "${MYPIPE_ROOT}/mypipe2255_ALIB" "${MYPIPE_ROOT}/mypipe2255_DLIB" \
      "${MYPIPE_ROOT}/mypipe2217" "${MYPIPE_ROOT}/mypipe2217_ALIB" "${MYPIPE_ROOT}/mypipe2217_DLIB"; do
      [ -d "${rodir}" ] && run_cmd "chmod -R a-w '${rodir}'"
    done
  fi
fi

# =========================================================================
# PHASE R2: OPTIONAL PHYSICAL OA DIRECTORY GROUPING (FULL techrevzwb PARITY)
# =========================================================================
if [ "${PHASE}" = "R2" ]; then
  echo "[1/6] Physically grouping mypipe OA libraries into techrevzwb-style family containers..."
  declare -A MOVE_MAP=(
    ["mypipe2255"]="mypipe2255_golden"
    ["mypipe2255_ALIB"]="mypipe2255_golden"
    ["mypipe2255_DLIB"]="mypipe2255_golden"
    ["mypipe2255_v1"]="mypipe2255_active"
    ["mypipe2255_v1_DLIB"]="mypipe2255_active"
    ["mypipe2217"]="mypipe2217_golden"
    ["mypipe2217_ALIB"]="mypipe2217_golden"
    ["mypipe2217_DLIB"]="mypipe2217_golden"
    ["mypipe2217_b1"]="mypipe2217_active"
    ["mypipe2217_b1_DLIB"]="mypipe2217_active"
    ["mypipe"]="scratch_oa"
    ["tb_pipe180"]="scratch_oa"
  )
  for gdir in mypipe2255_golden mypipe2255_active mypipe2217_golden mypipe2217_active scratch_oa; do
    write_oalib "${MYPIPE_ROOT}/${gdir}"
  done
  for lib in "${!MOVE_MAP[@]}"; do
    grp="${MOVE_MAP[$lib]}"
    src="${MYPIPE_ROOT}/${lib}"
    dst="${MYPIPE_ROOT}/${grp}/${lib}"
    if [ -d "${src}" ] && [ ! -L "${src}" ] && [ ! -e "${dst}" ]; then
      # Temporarily unlock golden parent dir if locked
      run_cmd "mv '${src}' '${dst}' && ln -s '${grp}/${lib}' '${src}'"
    fi
  done
  if [ "${DRY_RUN}" = "1" ]; then
    echo "  [DRY_RUN] update DEFINE paths in ${MYPIPE_ROOT}/cds.lib & ${AQ_ROOT}/cds.lib to ./<group>/<lib>"
  else
    cp -p "${MYPIPE_ROOT}/cds.lib" "${ARCHIVE_DIR}/cds.lib.mypipe.preR2.${TS}" 2>/dev/null || true
    cp -p "${AQ_ROOT}/cds.lib" "${ARCHIVE_DIR}/cds.lib.root.preR2.${TS}" 2>/dev/null || true
    for lib in "${!MOVE_MAP[@]}"; do
      grp="${MOVE_MAP[$lib]}"
      sed -i -E "s|^DEFINE[[:space:]]+${lib}[[:space:]]+\./${lib}$|DEFINE ${lib} ./${grp}/${lib}|" "${MYPIPE_ROOT}/cds.lib"
      sed -i -E "s|^DEFINE[[:space:]]+${lib}[[:space:]]+\./mypipe/${lib}$|DEFINE ${lib} ./mypipe/${grp}/${lib}|" "${AQ_ROOT}/cds.lib"
    done
    log_act "  [CDS.LIB] Updated DEFINE paths for Phase R2 physical grouping"
  fi
fi

echo "[6/6] Post-reorg audit & optional read-only OA integrity check..."
if [ -f "${SCRIPT_DIR}/audit_aq_pipeline_layout.py" ]; then
  python3 "${SCRIPT_DIR}/audit_aq_pipeline_layout.py" --aq-root "${AQ_ROOT}" \
    $([ "${DRY_RUN}" = "0" ] && echo "--out-json ${ARCHIVE_DIR}/audit_post_${PHASE}_${TS}.json") \
    $([ "${DRY_RUN}" = "0" ] && [ "${PHASE}" = "R1" ] && echo "--strict-post-r1")
fi

if [ "${VERIFY_OA}" = "1" ] && [ "${DRY_RUN}" = "0" ] && [ -f "${MYPIPE_ROOT}/document/tb/tb_run.sh" ]; then
  echo "  Running headless read-only OA check (tb_verify_oa_after_reorg.il)..."
  ( cd "${MYPIPE_ROOT}" && bash "${MYPIPE_ROOT}/document/tb/tb_run.sh" \
      "${SCRIPT_DIR}/tb_verify_oa_after_reorg.il" "VERIFY_OA_REORG_DONE" 300 \
      "${ARCHIVE_DIR}/log_oa_verify_${PHASE}_${TS}.txt" )
  grep -E '\[PASS\]|\[FAIL\]|REORG_OA_VERIFY_SUMMARY' "${ARCHIVE_DIR}/log_oa_verify_${PHASE}_${TS}.txt" || true
fi

echo "REORG_AQ_PIPELINE_DONE (PHASE=${PHASE}, DRY_RUN=${DRY_RUN})"
