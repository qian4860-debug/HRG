#!/usr/bin/env bash
# run_step04_signoff.sh -- Server-Hardened Step-04 Signoff Runner (Levels S1 -> S5)
#
# Built directly on server-proven run_step03_server.sh (ZERO B1..B9 regressions!):
#   - Auto-sources /tmp/step03_env.sh if present, else self-initializes SPECTRE211 & SLES12 libcrypto.
#   - Uses proven document/tb/tb_run.sh for ALL Virtuoso OA SKILL & netlist exports (B1).
#   - NEVER touches golden mypipe2255 / mypipe2217 / LTC2255 / LTC2217!
#   - Per-bench `|| true` isolation with wall-clock timing & rc tracking (B4).
#   - Stage-selectable via STAGES="S1 S2 S3 S4 S5" and fine-grained ONLY="s1_1_banba_signoff,..."
#   - Supports SPECTRE_EXTRA="++aps" for 3-5x faster S3/S5 full-transistor transient!
#
# Quick Start:
#   # [Step A] Safe Dry-Run (generates all S1-S5 benches, runs zero Spectre):
#   DRY_RUN=1 bash run_step04_signoff.sh
#
#   # [Step B] Apply OA fine-tune + re-export fresh 2255_v1 & 2217_b1 netlists + run Stage S1:
#   DRY_RUN=0 APPLY_OA=1 EXPORT_NL=1 STAGES="S1" nohup bash run_step04_signoff.sh > /tmp/step04_s1.log 2>&1 &
#
#   # [Step C] After S1 PASS, run S2 + S3 + S4 (principle schematic correctness MVG-Sch):
#   DRY_RUN=0 STAGES="S2 S3 S4" SPECTRE_EXTRA="++aps" nohup bash run_step04_signoff.sh > /tmp/step04_s234.log 2>&1 &
#
#   # [Step D] Full Silicon Robustness Signoff (S5: 5-Corner PVT + TranNoise + MC200):
#   DRY_RUN=0 STAGES="S5" SPECTRE_EXTRA="++aps" nohup bash run_step04_signoff.sh > /tmp/step04_s5.log 2>&1 &

set -uo pipefail

STEP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MYPIPE_ROOT="${MYPIPE_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
TB_DOC_DIR="${TB_DOC_DIR:-${MYPIPE_ROOT}/document/tb}"
TB2255_DIR="${TB2255_DIR:-${MYPIPE_ROOT}/mypipe2255_tb}"
TB2217_DIR="${TB2217_DIR:-${MYPIPE_ROOT}/mypipe2217_tb}"

DRY_RUN="${DRY_RUN:-1}"
APPLY_OA="${APPLY_OA:-0}"
EXPORT_NL="${EXPORT_NL:-0}"
STAGES="${STAGES:-S1}"
ONLY="${ONLY:-}"
SPECTRE_MT="${SPECTRE_MT:-4}"
SPECTRE_EXTRA="${SPECTRE_EXTRA:-}"
IREF_SHA_UA="${IREF_SHA_UA:-15}"
IREF_ST1_UA="${IREF_ST1_UA:-15}"
S2_N="${S2_N:-256}"
S3_N="${S3_N:-64}"
MC_RUNS="${MC_RUNS:-200}"

OUT_ROOT="${OUT_ROOT:-${TB2255_DIR}/results/step04_signoff}"
RAW_ROOT="${RAW_ROOT:-/tmp/gate_s04}"
BENCH_DIR="${OUT_ROOT}/benches"

DECK2255_DEF="${TB2255_DIR}/results/step02_stageM_run2/deck_2255v1_step02.scs"
DECK2217_DEF="${TB2217_DIR}/profile/deck_2217_pmap.scs"
DECK2255="${DECK2255:-${DECK2255_DEF}}"
DECK2217="${DECK2217:-${DECK2217_DEF}}"

mkdir -p "${OUT_ROOT}" "${RAW_ROOT}" "${BENCH_DIR}"

# ---------- [0] Cadence / Spectre Environment (B3 + B5 hardened) -------------
if [ -f /tmp/step03_env.sh ]; then
  # shellcheck disable=SC1091
  source /tmp/step03_env.sh
else
  for p in /opt/cadence/SPECTRE211/tools/bin /opt/cadence/IC618/tools/bin; do
    [ -d "$p" ] && export PATH="${p}:${PATH}"
  done
  for d in /opt/cadence/SPECTRE211/tools/lib/64bit/SuSE/SLES12 \
           /opt/cadence/SPECTRE211/tools/lib/64bit \
           /opt/cadence/IC618/tools/lib/64bit/SuSE/SLES12 \
           /opt/cadence/IC618/tools/lib/64bit; do
    [ -d "$d" ] && export LD_LIBRARY_PATH="${d}${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
  done
fi

echo "========================================================================"
echo " Step-04 Signoff Runner (Levels S1 -> S5)   STEP_DIR=${STEP_DIR}"
echo "   OUT_ROOT=${OUT_ROOT}  RAW_ROOT=${RAW_ROOT}"
echo "   DRY_RUN=${DRY_RUN}  APPLY_OA=${APPLY_OA}  EXPORT_NL=${EXPORT_NL}"
echo "   STAGES='${STAGES}'  ONLY='${ONLY}'  MT=${SPECTRE_MT}  EXTRA='${SPECTRE_EXTRA}'"
echo "   spectre -> $(command -v spectre || echo NOT_FOUND)"
echo "========================================================================"

run_il() {
  local script="$1" key="$2" tmo="$3" log="$4"
  find "${MYPIPE_ROOT}/mypipe2255_v1" "${MYPIPE_ROOT}/mypipe2217_b1" \
       -name '*.cdslck*' -delete 2>/dev/null || true
  ( cd "${MYPIPE_ROOT}" && bash "${TB_DOC_DIR}/tb_run.sh" "$script" "$key" "$tmo" "$log" || true )
}

# ---------- [1] Optional OA Fine-Tune on mypipe2255_v1 (SHA M171/420 & M170/178)
if [ "${APPLY_OA}" = "1" ]; then
  echo "[1/5] Running tb_fix_2255_step04_oa.il on mypipe2255_v1 (DRY_RUN=${DRY_RUN})..."
  FIX_LIB=mypipe2255_v1 DRY_RUN="${DRY_RUN}" CHECK_ALL=0 \
    run_il "${STEP_DIR}/tb_fix_2255_step04_oa.il" "FIX_2255_STEP04_DONE" 900 \
           "${OUT_ROOT}/log_oa_2255_step04.txt"
  grep -E 'STEP04_OA SUMMARY|SHA/|ERROR' "${OUT_ROOT}/log_oa_2255_step04.txt" || true
fi

# ---------- [2] Optional Fresh OA Netlist Export + Gate G-Real Body/Power Bind
if [ "${EXPORT_NL}" = "1" ] && [ "${DRY_RUN}" = "0" ]; then
  echo "[2/5] Exporting fresh OA netlists for mypipe2255_v1 & mypipe2217_b1..."
  DECK_V3_PY="${TB2255_DIR}/step02_stageM/tb_deck_v3.py"
  AUDIT_PY="${TB_DOC_DIR}/tb_netlist_audit.py"

  EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2255_s04" \
    run_il "${STEP_DIR}/tb_export_netlists_step04.il" "EXPORT_STEP04_DONE" 1200 \
           "${OUT_ROOT}/log_export_2255.txt"
  RAW_2255="$(find "${RAW_ROOT}/nl_2255_s04" -name input.scs 2>/dev/null | head -n 1 || true)"
  if [ -n "${RAW_2255}" ] && [ -f "${RAW_2255}" ]; then
    if [ -f "${DECK_V3_PY}" ]; then
      python3 "${DECK_V3_PY}" "${RAW_2255}" \
        --family 2255 --fix-body --unify-1p8v --fix-lmin --fix-res --fix-res-global \
        --fix-wl --fix-dlib --tie-top-dc --vdd 1.8 --soa --dc \
        --out "${OUT_ROOT}/deck_2255v1_step04.scs" || true
    else
      cp -f "${RAW_2255}" "${OUT_ROOT}/deck_2255v1_step04.scs"
    fi
    if [ -f "${OUT_ROOT}/deck_2255v1_step04.scs" ]; then
      DECK2255="${OUT_ROOT}/deck_2255v1_step04.scs"
      echo "  -> Updated DECK2255=${DECK2255}"
      [ -f "${AUDIT_PY}" ] && python3 "${AUDIT_PY}" "${DECK2255}" \
        --tag step04_2255v1 --out "${OUT_ROOT}" --expect-1p8v-core --check-core-res || true
    fi
  fi

  if [ -d "${MYPIPE_ROOT}/mypipe2217_b1/Top" ]; then
    EXPORT_LIB=mypipe2217_b1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2217_s04" \
      run_il "${STEP_DIR}/tb_export_netlists_step04.il" "EXPORT_STEP04_DONE" 1800 \
             "${OUT_ROOT}/log_export_2217.txt"
    RAW_2217="$(find "${RAW_ROOT}/nl_2217_s04" -name input.scs 2>/dev/null | head -n 1 || true)"
    if [ -n "${RAW_2217}" ] && [ -f "${RAW_2217}" ]; then
      if [ -f "${DECK_V3_PY}" ] && [ -f "${TB2217_DIR}/profile/power_map_2217.json" ]; then
        python3 "${DECK_V3_PY}" "${RAW_2217}" \
          --family 2217 --power-map "${TB2217_DIR}/profile/power_map_2217.json" \
          --fix-body --fix-lmin --fix-res --res-profile 2217_b1 --fix-dlib \
          --out "${OUT_ROOT}/deck_2217_b1_step04.scs" || true
      else
        cp -f "${RAW_2217}" "${OUT_ROOT}/deck_2217_b1_step04.scs"
      fi
      if [ -f "${OUT_ROOT}/deck_2217_b1_step04.scs" ]; then
        DECK2217="${OUT_ROOT}/deck_2217_b1_step04.scs"
        echo "  -> Updated DECK2217=${DECK2217}"
        [ -f "${AUDIT_PY}" ] && python3 "${AUDIT_PY}" "${DECK2217}" \
          --tag step04_2217_b1 --out "${OUT_ROOT}" --check-core-res || true
      fi
    fi
  fi
fi

# ---------- [3] Generate ALL S1..S5 Signoff Benches --------------------------
echo "[3/5] Generating Step-04 S1-S5 Signoff Spectre benches..."
GEN_ARGS=(
  --deck2255 "${DECK2255}"
  --model-dir "${STEP_DIR}"
  --out-dir "${BENCH_DIR}"
  --vdd 1.800
  --fs 10.88e6
  --iref-sha-uA "${IREF_SHA_UA}"
  --iref-st1-uA "${IREF_ST1_UA}"
  --s2-n "${S2_N}"
  --s3-n "${S3_N}"
  --mc-runs "${MC_RUNS}"
)
[ -f "${DECK2217}" ] && GEN_ARGS+=(--deck2217 "${DECK2217}")
python3 "${STEP_DIR}/tb_signoff_step04.py" "${GEN_ARGS[@]}"

if [ "${DRY_RUN}" = "1" ]; then
  echo "[DRY_RUN=1] All Step-04 S1-S5 benches generated cleanly. Stopping before Spectre."
  ls -la "${BENCH_DIR}"
  exit 0
fi

# ---------- [4] Execute Selected Stages (B4 per-bench isolation) -------------
run_spectre_bench() {
  local name="$1" scs="${BENCH_DIR}/tb_${1}.scs"
  local raw="${RAW_ROOT}/raw_${name}" log="${OUT_ROOT}/log_${name}.txt"
  if [ ! -f "${scs}" ]; then
    echo "  SKIP ${name} (missing ${scs})" | tee -a "${OUT_ROOT}/bench_rc.txt"
    return 0
  fi
  case ",${ONLY}," in
    ,,) ;;
    *,${name},*) ;;
    *) return 0 ;;
  esac
  mkdir -p "${raw}"
  find "${raw}" -mindepth 1 -delete 2>/dev/null || true
  local t0 t1 rc done_line
  t0=$(date +%s)
  echo "  RUN  ${name} (+mt=${SPECTRE_MT} ${SPECTRE_EXTRA})"
  # shellcheck disable=SC2086
  spectre -64 +mt="${SPECTRE_MT}" ${SPECTRE_EXTRA} -format psfascii \
    -raw "${raw}" =log "${log}" "${scs}" \
    > "${OUT_ROOT}/stdout_${name}.txt" 2>&1
  rc=$?
  t1=$(date +%s)
  done_line=$(grep -oE 'spectre completes with .*' "${log}" 2>/dev/null | tail -1)
  echo "${name} rc=${rc} secs=$((t1-t0)) ${done_line}" >> "${OUT_ROOT}/bench_rc.txt"
  touch "${OUT_ROOT}/.${name}_done"
  echo "    -> rc=${rc} $((t1-t0))s ${done_line}"
  return 0
}

has_stage() {
  case " ${STAGES} " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}

echo "[4/5] Running Spectre signoff stages: ${STAGES}"
if has_stage "S1"; then
  for b in s1_1_banba_signoff s1_2a_sha_ol_noise s1_2b_sha_cmfb_128cyc \
           s1_3a_amp1_ol_stb s1_3b_stage1_129pt s1_4_sar11_full_tran \
           s1_5a_2217_b1_greal s1_5b_2217_amp4; do
    run_spectre_bench "$b"
  done
fi

if has_stage "S2"; then
  for b in s2_1a_hybrid14_fft_mid s2_1b_hybrid14_fft_nyq \
           s2_2_hybrid14_imd3 s2_3_hybrid14_inl_dnl; do
    run_spectre_bench "$b"
  done
fi

if has_stage "S3"; then
  for b in s3_1_full_xtor_top_fft s3_2_full_xtor_pkg_pwr; do
    run_spectre_bench "$b"
  done
fi

if has_stage "S4"; then
  run_spectre_bench "s4_1_hrg_tdm_fullchain"
fi

if has_stage "S5"; then
  for b in s5_1_pvt_tt_27_1p80 s5_1_pvt_ff_m40_1p98 s5_1_pvt_ss_85_1p62 \
           s5_1_pvt_fs_27_1p80 s5_1_pvt_sf_27_1p80 \
           s5_2_trannoise_fft s5_3_mc200_mismatch; do
    run_spectre_bench "$b"
  done
fi

# ---------- [5] Hardened Signoff Gate Evaluation -----------------------------
echo "[5/5] Running hardened tb_post_signoff_step04.py evaluator..."
python3 "${STEP_DIR}/tb_post_signoff_step04.py" \
  --out-root "${OUT_ROOT}" --raw-root "${RAW_ROOT}" || true

echo "STEP04_SIGNOFF_ALL_DONE -> ${OUT_ROOT}/SIGNOFF_REPORT_step04.md"
