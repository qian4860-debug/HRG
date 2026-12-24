#!/usr/bin/env bash
# run_step19_dual_track.sh -- Stage-Gated Dual-Track Server Runner (NO calendar schedule, ZERO OA mutation by default)
#
# Track 1 (mypipe2255_v1 Hardening -- strictly disjoint Batch 1 vs Batch 2!):
#   - T1_FAST : 9 benches -- T1-2 (AMP1 5-corner PVT) + T1-3c/3d (Cin AC) + T1-1a (SOA baseline) + T1-1b (DAC1 5p0v + QFN-32 PDN + Power)
#   - T1_FULL : 8 remaining benches -- T1-1c (S2-1b SW=3.0) + T1-1d (S3-1 5p0v + Power) + T1-3 (5-seed S5-2 Tran-Noise) + T1-4 (MC200 mismatch)
#   - T1_ALL  : all 17 Track 1 benches (T1_FAST + T1_FULL)
# Track 2 (mypipe2217_b1 Stage K3-0 & K3-1):
#   - K3      : 6 benches -- K3-0a (1.8V powered Top DC), K3-0b (3.3V SOA audit), K3-1a..1d (BANDGAP/REG, SH_BIAS/CMFB, AMP4/5, AMP18/13/12/16)
#
# Quick Start:
#   # [Batch 0] Safe Dry-Run (generates all 23 benches + OA Phase 1B & K2c JSONs, zero Spectre):
#   DRY_RUN=1 bash run_step19_dual_track.sh
#
#   # [Batch 1] Fast Decisive Gate (Track 1 SOA/DAC1-5v/QFN32/AMP1-PVT5 + Track 2 K3-0/K3-1):
#   DRY_RUN=0 TRACKS="T1_FAST K3" SPECTRE_MT=8 bash run_step19_dual_track.sh
#
#   # [Batch 2] Full Robustness Closure (5-seed S5-2 Tran-Noise + S3-1/S2-1b + MC200 Mismatch):
#   DRY_RUN=0 TRACKS="T1_FULL" SPECTRE_MT=8 bash run_step19_dual_track.sh

set -uo pipefail
export PYTHONDONTWRITEBYTECODE=1

STEP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MYPIPE_ROOT="${MYPIPE_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
TB2255_DIR="${TB2255_DIR:-${MYPIPE_ROOT}/mypipe2255_tb}"
S18_DIR="${S18_DIR:-${TB2255_DIR}/step18_signoff}"
S18_RES="${S18_RES:-${TB2255_DIR}/results/step18_signoff}"
S18_BENCHES="${S18_BENCHES:-${S18_RES}/benches}"

DECK2255="${DECK2255:-${S18_RES}/deck_2255v1_step18.scs}"
DECK2217="${DECK2217:-${TB2255_DIR}/results/step15_signoff/deck_2217_b1_step15.scs}"
if [ ! -f "${DECK2217}" ] && [ -f "${S18_BENCHES}/tb_s1_5a_2217_b1_greal.scs" ]; then
  DECK2217="${S18_BENCHES}/tb_s1_5a_2217_b1_greal.scs"
fi

DRY_RUN="${DRY_RUN:-1}"
TRACKS="${TRACKS:-T1_FAST K3}"
ONLY="${ONLY:-}"
SPECTRE_MT="${SPECTRE_MT:-8}"
SPECTRE_EXTRA="${SPECTRE_EXTRA:-++aps}"

OUT_ROOT="${OUT_ROOT:-${TB2255_DIR}/results/step19_hardening}"
RAW_ROOT="${RAW_ROOT:-/tmp/gate_s19}"
BENCH_DIR="${OUT_ROOT}/benches"

mkdir -p "${OUT_ROOT}" "${RAW_ROOT}" "${BENCH_DIR}"

# Auto-source Cadence/Spectre environment from Step-18 if present
if [ -f "${S18_DIR}/step18_env.sh" ]; then
  # shellcheck disable=SC1091
  source "${S18_DIR}/step18_env.sh"
fi

echo "========================================================================"
echo " Step-19 Dual-Track Hardening & 2217 K3 Runner  STEP_DIR=${STEP_DIR}"
echo "   OUT_ROOT=${OUT_ROOT}  RAW_ROOT=${RAW_ROOT}"
echo "   DRY_RUN=${DRY_RUN}  TRACKS='${TRACKS}'  ONLY='${ONLY}'  MT=${SPECTRE_MT}"
echo "   DECK2255=${DECK2255}"
echo "   DECK2217=${DECK2217}"
echo "   spectre -> $(command -v spectre || echo NOT_FOUND)"
echo "========================================================================"

echo "[1/4] Generating Track 1 (mypipe2255_v1 Hardening) benches + OA Phase 1B checklist..."
python3 "${STEP_DIR}/tb_2255_step19_hardening.py" \
  --step18-benches "${S18_BENCHES}" \
  --deck2255 "${DECK2255}" \
  --out-dir "${BENCH_DIR}" \
  --csv-dir "${BENCH_DIR}"
rc1=$?
if [ "${rc1}" -ne 0 ]; then
  echo "FATAL: tb_2255_step19_hardening.py failed (rc=${rc1})!" >&2
  exit "${rc1}"
fi

echo "[2/4] Generating Track 2 (mypipe2217_b1 Stage K3-0 & K3-1) benches + K2c static audit..."
python3 "${STEP_DIR}/tb_2217_k3_bench_gen.py" \
  --deck2217 "${DECK2217}" \
  --out-dir "${BENCH_DIR}"
rc2=$?
if [ "${rc2}" -ne 0 ]; then
  echo "FATAL: tb_2217_k3_bench_gen.py failed (rc=${rc2})!" >&2
  exit "${rc2}"
fi

if [ "${DRY_RUN}" = "1" ]; then
  echo "[DRY_RUN=1] Generated all 23 dual-track Step-19 benches + OA Phase 1B & K2c JSONs. Stopping before Spectre."
  ls -la "${BENCH_DIR}"
  exit 0
fi

run_bench() {
  local name="$1" scs="${BENCH_DIR}/tb_${1}.scs"
  local raw="${RAW_ROOT}/raw_${name}" log="${OUT_ROOT}/log_${name}.txt"
  if [ ! -f "${scs}" ]; then
    echo "  SKIP ${name} (missing ${scs})" | tee -a "${OUT_ROOT}/bench_rc_s19.txt"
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
  echo "${name} rc=${rc} secs=$((t1-t0)) ${done_line}" >> "${OUT_ROOT}/bench_rc_s19.txt"
  echo "    -> rc=${rc} $((t1-t0))s ${done_line}"
}

has_track() {
  case " ${TRACKS} " in
    *" $1 "*) return 0 ;;
    *) return 1 ;;
  esac
}

echo "[3/4] Running Spectre tracks: ${TRACKS}"
if has_track "T1_FAST" || has_track "T1_ALL"; then
  for b in \
    t1_2_amp1_pvt5_tt_27_1p80 t1_2_amp1_pvt5_ff_m40_1p98 t1_2_amp1_pvt5_ss_85_1p62 \
    t1_2_amp1_pvt5_fs_27_1p80 t1_2_amp1_pvt5_sf_27_1p80 \
    t1_3c_cin_ac_sw3p5 t1_3d_cin_ac_sw3p0 \
    t1_1a_s3_2_soa_baseline t1_1b_s3_2_dac1_5v_qfn32; do
    run_bench "${b}"
  done
fi

if has_track "T1_FULL" || has_track "T1_ALL"; then
  for b in \
    t1_1c_s2_1b_dac1_5v_sw3p0 t1_1d_s3_1_dac1_5v_pwr \
    t1_3_trannoise_seed1 t1_3_trannoise_seed2 t1_3_trannoise_seed3 \
    t1_3_trannoise_seed4 t1_3_trannoise_seed5 \
    t1_4_mc200_sha_amp1_diag; do
    run_bench "${b}"
  done
fi

if has_track "K3"; then
  for b in \
    k3_0a_2217_top_dc_1p8v_safe k3_0b_2217_top_dc_3p3v_audit \
    k3_1a_2217_bandgap_reg k3_1b_2217_sh_bias_cmfb \
    k3_1c_2217_amp4_amp5_1p8v k3_1d_2217_core_opamps_1p8v; do
    run_bench "${b}"
  done
fi

echo "[4/4] Running hardened tb_post_step19_audit.py (ZERO SPECTRE-17237 blind spot)..."
python3 "${STEP_DIR}/tb_post_step19_audit.py" --out-root "${OUT_ROOT}" --raw-root "${RAW_ROOT}"
echo "STEP19_DUAL_TRACK_DONE -> ${OUT_ROOT}/STEP19_DUAL_AUDIT_REPORT.md"
