#!/usr/bin/env bash
# run_step03_closure_and_2217.sh -- Step-03 Unattended Runner (2255 Stage-M Closure + 2217 Stage-K2/K3)
#
# Built-in hardening against ALL server operational traps from Step-02:
#   1. SLES12 libcrypto.so.10 LD_LIBRARY_PATH auto-recovery for Virtuoso/Spectre
#   2. Unattended nohup/setsid friendly (NEVER relies on interactive timeout; runs +mt=4!)
#   3. DRY_RUN=1 default safety; NEVER touches golden mypipe2255 / mypipe2217 / LTC2255 / LTC2217!
#   4. Runs OA schCheck+dbSave (OSSHNL-109 fix) before netlisting when APPLY_OA=1
#   5. Runs hardened tb_post_step03.py (anti-wrap PM, direct noiseless RTI, M3b >=200uA guard!)
#
# Usage:
#   # Dry-run bench generation & OA dry-check:
#   DRY_RUN=1 bash run_step03_closure_and_2217.sh
#
#   # Full unattended background execution (recommended on server!):
#   DRY_RUN=0 APPLY_OA=1 RUN_2217_K2=1 nohup bash run_step03_closure_and_2217.sh \
#       > /tmp/step03_run.log 2>&1 &
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MYPIPE_ROOT="${MYPIPE_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
TB_DOC_DIR="${TB_DOC_DIR:-${MYPIPE_ROOT}/document/tb}"
TB2255_DIR="${TB2255_DIR:-${MYPIPE_ROOT}/mypipe2255_tb}"
TB2217_DIR="${TB2217_DIR:-${MYPIPE_ROOT}/mypipe2217_tb}"

DRY_RUN="${DRY_RUN:-1}"
APPLY_OA="${APPLY_OA:-0}"
RUN_2217_K2="${RUN_2217_K2:-0}"
SPECTRE_MT="${SPECTRE_MT:-4}"
IREF_SHA_UA="${IREF_SHA_UA:-10}"
IREF_ST1_UA="${IREF_ST1_UA:-10}"

OUT_ROOT="${OUT_ROOT:-${TB2255_DIR}/results/step03_closure}"
RAW_ROOT="${RAW_ROOT:-/tmp/gate_m3}"
BENCH_DIR="${OUT_ROOT}/benches"

DECK2255="${DECK2255:-${TB2255_DIR}/results/step02_stageM_run2/deck_2255v1_step02.scs}"
DECK2217="${DECK2217:-${TB2217_DIR}/profile/deck_2217_pmap.scs}"

mkdir -p "${OUT_ROOT}" "${RAW_ROOT}" "${BENCH_DIR}"

# [0] SLES12 libcrypto.so.10 / Cadence library recovery
for d in /usr/lib64 /lib64 /mnt/eda/cadence/IC618/tools/lib/64bit /mnt/eda/cadence/SPECTRE201/tools/lib/64bit; do
  if [ -d "${d}" ]; then
    case ":${LD_LIBRARY_PATH:-}:" in
      *":${d}:"*) ;;
      *) export LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+${LD_LIBRARY_PATH}:}${d}" ;;
    esac
  fi
done

echo "================================================================"
echo " Step 03 Closure + 2217 K2 Runner"
echo "   SCRIPT_DIR  = ${SCRIPT_DIR}"
echo "   OUT_ROOT    = ${OUT_ROOT}"
echo "   RAW_ROOT    = ${RAW_ROOT}"
echo "   DRY_RUN     = ${DRY_RUN}"
echo "   APPLY_OA    = ${APPLY_OA}"
echo "   RUN_2217_K2 = ${RUN_2217_K2}"
echo "   SPECTRE_MT  = ${SPECTRE_MT}"
echo "================================================================"

# [1] Optional OA Repair for mypipe2255_v1 (SHA /3+M277+L=350n, AMP4, BANDGAP, OSSHNL-109 schCheck+dbSave)
if [ "${APPLY_OA}" = "1" ]; then
  echo "[1/5] Running tb_fix_2255_step03_oa.il on mypipe2255_v1 (DRY_RUN=${DRY_RUN})..."
  FIX_LIB=mypipe2255_v1 DRY_RUN="${DRY_RUN}" SHA_SCALE_M=1 \
    virtuoso -nograph -restore "${SCRIPT_DIR}/tb_fix_2255_step03_oa.il" \
    -log "${OUT_ROOT}/log_oa_2255_step03.txt" || true
fi

# [2] Optional Stage K2 OA Repair for cloned mypipe2217_b1 (NEVER modifies golden mypipe2217!)
if [ "${RUN_2217_K2}" = "1" ]; then
  echo "[2/5] Running Stage K2 on cloned mypipe2217_b1 (DRY_RUN=${DRY_RUN})..."
  if [ ! -d "${MYPIPE_ROOT}/mypipe2217_b1" ] && [ "${DRY_RUN}" = "0" ]; then
    SRC_LIB=mypipe2217 SRCDLIB=mypipe2217_DLIB DST_LIB=mypipe2217_b1 DST_DLIB=mypipe2217_b1_DLIB \
      bash "${TB_DOC_DIR}/tb_clone_setup.sh"
  fi
  SRC_LIB=LTC2217 FIX_LIB=mypipe2217_b1 PROFILE=b1 DRY_RUN="${DRY_RUN}" \
    OUT_CSV="${OUT_ROOT}/cap_audit_2217_b1.csv" \
    virtuoso -nograph -restore "${SCRIPT_DIR}/tb_fix_2217_k2_clone_s2s3.il" \
    -log "${OUT_ROOT}/log_oa_2217_k2.txt" || true
fi

# [3] Generate all 9 Step-03 Spectre benches (idempotent deck patch + dual clk_mode + noiseless RTI)
echo "[3/5] Generating Step-03 Spectre benches..."
GEN_ARGS=(
  --deck2255 "${DECK2255}"
  --model-dir "${SCRIPT_DIR}"
  --out-dir "${BENCH_DIR}"
  --vdd 1.8
  --fs 10.88e6
  --iref-sha-uA "${IREF_SHA_UA}"
  --iref-st1-uA "${IREF_ST1_UA}"
)
if [ -f "${DECK2217}" ]; then
  GEN_ARGS+=(--deck2217 "${DECK2217}")
fi
python3 "${SCRIPT_DIR}/tb_bench_step03.py" "${GEN_ARGS[@]}"

if [ "${DRY_RUN}" = "1" ]; then
  echo "[DRY_RUN=1] All benches generated cleanly. Stopping before Spectre launch."
  ls -la "${BENCH_DIR}"
  exit 0
fi

# Helper: run one Spectre bench cleanly with +mt and psfascii
run_spectre_bench() {
  local name="$1"
  local scs="${BENCH_DIR}/tb_${name}.scs"
  local raw="${RAW_ROOT}/raw_${name}"
  local log="${OUT_ROOT}/log_${name}.txt"
  if [ ! -f "${scs}" ]; then
    echo "  SKIP ${name}: ${scs} not found"
    return 0
  fi
  mkdir -p "${raw}"
  echo "  RUN  ${name} (+mt=${SPECTRE_MT}) -> ${log}"
  spectre -64 +mt="${SPECTRE_MT}" -format psfascii -raw "${raw}" "=log" "${log}" "${scs}"
  touch "${OUT_ROOT}/.${name}_done"
}

# [4] Execute benches in strict Stage-M closure -> Stage-H2/H3 -> Stage-K3 dependency order
echo "[4/5] Running Spectre benches in dependency order..."
run_spectre_bench "m1_ref_banba"
run_spectre_bench "m1_ref_orig_patched"
run_spectre_bench "m3a_sha_ol_noise"
run_spectre_bench "m3b_sha_cmfb_real"
run_spectre_bench "m4_ish_hrg_piezo"
run_spectre_bench "m5_stage1_65pt_v2"
run_spectre_bench "h3_sar11_core_tran"
run_spectre_bench "h2_top_hybrid14_v2"
if [ -f "${BENCH_DIR}/tb_k2_k3_2217_amp4.scs" ]; then
  run_spectre_bench "k2_k3_2217_amp4"
fi

# [5] Hardened Gate Evaluation
echo "[5/5] Running hardened tb_post_step03.py gate evaluator..."
python3 "${SCRIPT_DIR}/tb_post_step03.py" \
  --mode step03 \
  --out-root "${OUT_ROOT}" \
  --raw-root "${RAW_ROOT}"

echo "STEP03_CLOSURE_ALL_DONE -> ${OUT_ROOT}/GATE_REPORT_step03.md"
