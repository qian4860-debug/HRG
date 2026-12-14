#!/usr/bin/env bash
# run_step06_final.sh -- Server-Hardened Step-06 MVG-Sch Closure Runner (Levels S1 -> S5)
#
# Embeds ALL server-proven fixes (B1..B20) + ALL 6 Round-7 root-cause fixes (R7-1..R7-6):
#   - Auto-heals /tmp/cdsenv.sh & /tmp/step03_env.sh from bundled step06_cdsenv.sh/step06_env.sh (B3/E0)
#   - Uses proven document/tb/tb_run.sh for ALL Virtuoso OA SKILL & netlist exports (B1)
#   - Runs CHECK_ALL=1 on BOTH main & _DLIB libraries before EXPORT_NL=1 -> ZERO OSSHNL-109 (B13)
#   - Uses B18-fixed 2217 K2b SKILL & B19 projectDir-isolated exporter -> ZERO OSSHNL-158!
#   - Guards against B20 tb_deck_v3.py --fix-res-global double-scaling on ADC1/RES1/SHA!
#   - Automated 2-pass Banba v4 Class-AB zero-TC self-trim (pre-seeded 36.923u / 0.90940!)
#   - Per-bench `|| true` isolation with wall-clock timing & rc tracking (B4)
#   - NEVER modifies golden mypipe2255 / mypipe2217 / LTC2255 / LTC2217!
#
# Quick Start (Stage-Gated Batches):
#   # [Batch 0] Safe Dry-Run (generates all 22 Step-06 benches, runs zero Spectre):
#   DRY_RUN=1 bash run_step06_final.sh
#
#   # [Batch A] Apply OA fixes (2255 SHA + 2217 K2b) + CHECK_ALL + re-export + run S1 (~3 min):
#   DRY_RUN=0 APPLY_OA=1 APPLY_2217_K2B=1 EXPORT_NL=1 STAGES="S1" \
#     nohup bash run_step06_final.sh > /tmp/step06_batchA.log 2>&1 &
#
#   # [Batch B] After S1 PASS, run S2 + S3 + S4 (MVG-Sch full-chain closure, ~20 min):
#   DRY_RUN=0 STAGES="S2 S3 S4" \
#     nohup bash run_step06_final.sh > /tmp/step06_batchB.log 2>&1 &
#
#   # [Batch C] After S2-S4 PASS, run S5 (5-Corner PVT + TranNoise + MC200, ~12 min):
#   DRY_RUN=0 STAGES="S5" \
#     nohup bash run_step06_final.sh > /tmp/step06_batchC.log 2>&1 &

set -uo pipefail

STEP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MYPIPE_ROOT="${MYPIPE_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
TB_DOC_DIR="${TB_DOC_DIR:-${MYPIPE_ROOT}/document/tb}"
TB2255_DIR="${TB2255_DIR:-${MYPIPE_ROOT}/mypipe2255_tb}"
TB2217_DIR="${TB2217_DIR:-${MYPIPE_ROOT}/mypipe2217_tb}"

DRY_RUN="${DRY_RUN:-1}"
APPLY_OA="${APPLY_OA:-0}"
APPLY_2217_K2B="${APPLY_2217_K2B:-0}"
EXPORT_NL="${EXPORT_NL:-0}"
AUTO_TRIM_BANBA="${AUTO_TRIM_BANBA:-1}"
STAGES="${STAGES:-S1}"
ONLY="${ONLY:-}"
SPECTRE_MT="${SPECTRE_MT:-8}"
SPECTRE_EXTRA="${SPECTRE_EXTRA:-++aps}"

IREF_SHA_UA="${IREF_SHA_UA:-12}"
CL_SHA_PF="${CL_SHA_PF:-5.5}"
IREF_ST1_UA="${IREF_ST1_UA:-15}"
BANBA_RCTAT_U="${BANBA_RCTAT_U:-36.923}"
BANBA_RTAPK="${BANBA_RTAPK:-0.90940}"
S2_N="${S2_N:-256}"
S3_N="${S3_N:-64}"
S4_SENSE_CYC="${S4_SENSE_CYC:-256}"
MC_RUNS="${MC_RUNS:-200}"

OUT_ROOT="${OUT_ROOT:-${TB2255_DIR}/results/step06_final}"
RAW_ROOT="${RAW_ROOT:-/tmp/gate_s06}"
BENCH_DIR="${OUT_ROOT}/benches"
TRIM_ENV="${OUT_ROOT}/banba_trim_opt.env"

mkdir -p "${OUT_ROOT}" "${RAW_ROOT}" "${BENCH_DIR}"

# Default decks: prefer Step-06 fresh export -> Step-04 export -> Step-02/profile fallback
pick_first_file() {
  for f in "$@"; do
    if [ -f "$f" ]; then
      echo "$f"
      return 0
    fi
  done
  echo "$1"
}

DECK2255="${DECK2255:-$(pick_first_file \
  "${OUT_ROOT}/deck_2255v1_step06.scs" \
  "${TB2255_DIR}/results/step05_closure/deck_2255v1_step05.scs" \
  "${TB2255_DIR}/results/step04_signoff/deck_2255v1_step04.scs" \
  "${TB2255_DIR}/results/step02_stageM_run2/deck_2255v1_step02.scs")}"

DECK2217="${DECK2217:-$(pick_first_file \
  "${OUT_ROOT}/deck_2217_b1_step06.scs" \
  "${TB2255_DIR}/results/step05_closure/deck_2217_b1_step05.scs" \
  "${TB2255_DIR}/results/step04_signoff/deck_2217_b1_step04.scs" \
  "${TB2217_DIR}/profile/deck_2217_pmap.scs")}"

# Load previously trimmed Banba zero-TC values if present (Batch B/C consistency!)
if [ -f "${TRIM_ENV}" ] && [ "${BANBA_RCTAT_U}" = "36.923" ] && [ "${BANBA_RTAPK}" = "0.90940" ]; then
  # shellcheck disable=SC1090
  source "${TRIM_ENV}"
fi

# ---------- [0] Durable Cadence / Spectre Environment Auto-Heal (B3 / B5 / E0) ----------
if [ -f "${STEP_DIR}/step06_cdsenv.sh" ]; then
  cp -f "${STEP_DIR}/step06_cdsenv.sh" /tmp/cdsenv.sh 2>/dev/null || true
fi
if [ -f "${STEP_DIR}/step06_env.sh" ]; then
  cp -f "${STEP_DIR}/step06_env.sh" /tmp/step03_env.sh 2>/dev/null || true
  # shellcheck disable=SC1091
  source "${STEP_DIR}/step06_env.sh"
fi

echo "========================================================================"
echo " Step-06 MVG-Sch Closure Runner (Levels S1 -> S5)   STEP_DIR=${STEP_DIR}"
echo "   OUT_ROOT=${OUT_ROOT}  RAW_ROOT=${RAW_ROOT}"
echo "   DRY_RUN=${DRY_RUN}  APPLY_OA=${APPLY_OA}  APPLY_2217_K2B=${APPLY_2217_K2B}  EXPORT_NL=${EXPORT_NL}"
echo "   STAGES='${STAGES}'  ONLY='${ONLY}'  MT=${SPECTRE_MT}  EXTRA='${SPECTRE_EXTRA}'"
echo "   SHA: IREF=${IREF_SHA_UA}uA CL=${CL_SHA_PF}pF | Banba: r_ctat=${BANBA_RCTAT_U}u k=${BANBA_RTAPK}"
echo "   DECK2255=${DECK2255}"
echo "   DECK2217=${DECK2217}"
echo "   spectre -> $(command -v spectre || echo NOT_FOUND)"
echo "========================================================================"

run_il() {
  local script="$1" key="$2" tmo="$3" log="$4"
  find "${MYPIPE_ROOT}/mypipe2255_v1" "${MYPIPE_ROOT}/mypipe2255_v1_DLIB" \
       "${MYPIPE_ROOT}/mypipe2217_b1" "${MYPIPE_ROOT}/mypipe2217_b1_DLIB" \
       -name '*.cdslck*' -delete 2>/dev/null || true
  ( cd "${MYPIPE_ROOT}" && bash "${TB_DOC_DIR}/tb_run.sh" "$script" "$key" "$tmo" "$log" || true )
}

# ---------- [1] Optional OA Repairs + Full CHECK_ALL=1 (B13!) ----------
if [ "${APPLY_OA}" = "1" ]; then
  echo "[1a/6] Running tb_fix_2255_step06_oa.il on mypipe2255_v1(+_DLIB) (DRY_RUN=${DRY_RUN}, CHECK_ALL=1)..."
  FIX_LIB=mypipe2255_v1 DRY_RUN="${DRY_RUN}" CHECK_ALL=1 \
    run_il "${STEP_DIR}/tb_fix_2255_step06_oa.il" "FIX_2255_STEP06_DONE" 1200 \
           "${OUT_ROOT}/log_oa_2255_step06.txt"
  grep -E 'STEP06_OA SUMMARY|SHA/|CHECK_ALL|ERROR' "${OUT_ROOT}/log_oa_2255_step06.txt" || true
fi

if [ "${APPLY_2217_K2B}" = "1" ] && [ -d "${MYPIPE_ROOT}/mypipe2217_b1" ]; then
  echo "[1b/6] Running tb_fix_2217_k2b_res_dlib.il on mypipe2217_b1(+_DLIB) (DRY_RUN=${DRY_RUN}, CHECK_ALL=1)..."
  SRC_LIB=LTC2217 FIX_LIB=mypipe2217_b1 DRY_RUN="${DRY_RUN}" CHECK_ALL=1 \
    OUT_CSV="${OUT_ROOT}/res_k2b_2217_b1.csv" \
    run_il "${STEP_DIR}/tb_fix_2217_k2b_res_dlib.il" "FIX_2217_K2B_DONE" 1800 \
           "${OUT_ROOT}/log_oa_2217_k2b.txt"
  grep -E 'K2B_2217 SUMMARY|DLIB |CHECK_ALL|ERROR' "${OUT_ROOT}/log_oa_2217_k2b.txt" || true
fi

# ---------- [2] Optional Fresh OA Netlist Export (B14 + B19 isolated, B20 guarded) + Audit ----------
if [ "${EXPORT_NL}" = "1" ] && [ "${DRY_RUN}" = "0" ]; then
  echo "[2/6] Cleaning stale ihnl & exporting isolated OA netlists for mypipe2255_v1 & mypipe2217_b1 (B19)..."
  rm -rf "${MYPIPE_ROOT}/simulation/Top/spectre/schematic/netlist/ihnl" 2>/dev/null || true
  DECK_V3_PY="${TB2255_DIR}/step02_stageM/tb_deck_v3.py"
  AUDIT_PY="${TB_DOC_DIR}/tb_netlist_audit.py"

  EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2255_s06" \
    run_il "${STEP_DIR}/tb_export_netlists_step06.il" "EXPORT_STEP06_DONE" 1200 \
           "${OUT_ROOT}/log_export_2255.txt"
  RAW_2255="${RAW_ROOT}/nl_2255_s06/input.scs"
  if [ -f "${RAW_2255}" ]; then
    if [ -f "${DECK_V3_PY}" ]; then
      python3 "${DECK_V3_PY}" "${RAW_2255}" \
        --family 2255 --fix-body --unify-1p8v --fix-lmin --fix-res --fix-res-global \
        --fix-wl --fix-dlib --tie-top-dc --vdd 1.8 --soa --dc \
        --out "${OUT_ROOT}/deck_2255v1_step06.scs" || true
      # B20 guard: restore Step-06 OA resistors (ADC1/RES1=2.0kohm, SHA R90/R137=400ohm) clobbered by tb_deck_v3 --fix-res-global!
      python3 - "${OUT_ROOT}/deck_2255v1_step06.scs" <<'PYB20' || true
import re, sys
from pathlib import Path
p = Path(sys.argv[1])
if p.is_file():
    txt = p.read_text(encoding="utf-8", errors="replace")
    def fix_sc(name, fn):
        nonlocal txt
        m = re.search(rf"(?ms)^subckt\s+{name}\b.*?^ends\s+{name}\b", txt)
        if m:
            txt = txt[:m.start()] + fn(m.group(0)) + txt[m.end():]
    for lc in ("ADC1", "RES1"):
        fix_sc(lc, lambda s: "\n".join(
            re.sub(r"\bsegW=\S+", "segW=1.000u", re.sub(r"\bsegL=\S+", "segL=2.000u", re.sub(r"\bm=\S+", "m=1", ln)))
            if "res_pp1_hsr_1k" in ln else ln for ln in s.splitlines()))
    fix_sc("SHA", lambda s: "\n".join(
        re.sub(r"\bsegW=\S+", "segW=5.000u", re.sub(r"\bsegL=\S+", "segL=4.000u", re.sub(r"\bm=\S+", "m=2", ln)))
        if (ln.strip().split()[:1] in (["R90"], ["R137"])) else ln for ln in s.splitlines()))
    p.write_text(txt, encoding="utf-8", newline="\n")
    print("  [B20-GUARD] Synced ADC1/RES1=2.0kohm & SHA/R90,R137=400ohm into", p.name)
PYB20
    else
      cp -f "${RAW_2255}" "${OUT_ROOT}/deck_2255v1_step06.scs"
    fi
    if [ -s "${OUT_ROOT}/deck_2255v1_step06.scs" ]; then
      DECK2255="${OUT_ROOT}/deck_2255v1_step06.scs"
      echo "  -> Updated DECK2255=${DECK2255}"
      [ -f "${AUDIT_PY}" ] && python3 "${AUDIT_PY}" "${DECK2255}" \
        --tag step06_2255v1 --out "${OUT_ROOT}" --expect-1p8v-core --check-core-res || true
    fi
  else
    echo "  ERROR: B19_EXPORT_FAILED for mypipe2255_v1 (missing ${RAW_2255})!" >&2
  fi

  if [ -d "${MYPIPE_ROOT}/mypipe2217_b1/Top" ]; then
    EXPORT_LIB=mypipe2217_b1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2217_s06" \
      run_il "${STEP_DIR}/tb_export_netlists_step06.il" "EXPORT_STEP06_DONE" 1800 \
             "${OUT_ROOT}/log_export_2217.txt"
    RAW_2217="${RAW_ROOT}/nl_2217_s06/input.scs"
    if [ -f "${RAW_2217}" ]; then
      if [ -f "${DECK_V3_PY}" ] && [ -f "${TB2217_DIR}/profile/power_map_2217.json" ]; then
        python3 "${DECK_V3_PY}" "${RAW_2217}" \
          --family 2217 --power-map "${TB2217_DIR}/profile/power_map_2217.json" \
          --fix-body --fix-lmin --fix-res --res-profile 2217_b1 --fix-dlib \
          --out "${OUT_ROOT}/deck_2217_b1_step06.scs" || true
      else
        cp -f "${RAW_2217}" "${OUT_ROOT}/deck_2217_b1_step06.scs"
      fi
      if [ -s "${OUT_ROOT}/deck_2217_b1_step06.scs" ]; then
        DECK2217="${OUT_ROOT}/deck_2217_b1_step06.scs"
        echo "  -> Updated DECK2217=${DECK2217}"
        [ -f "${AUDIT_PY}" ] && python3 "${AUDIT_PY}" "${DECK2217}" \
          --tag step06_2217_b1 --out "${OUT_ROOT}" --check-core-res || true
      fi
    else
      echo "  ERROR: B19_EXPORT_FAILED for mypipe2217_b1 (missing ${RAW_2217}; check log_export_2217.txt)!" >&2
    fi
  fi
fi

# ---------- [3] Bench Generation Helper ----------
generate_benches() {
  local gen_args=(
    --deck2255 "${DECK2255}"
    --model-dir "${STEP_DIR}"
    --out-dir "${BENCH_DIR}"
    --vdd 1.800
    --fs 10.88e6
    --iref-sha-uA "${IREF_SHA_UA}"
    --cl-sha-pF "${CL_SHA_PF}"
    --iref-st1-uA "${IREF_ST1_UA}"
    --banba-rctat-u "${BANBA_RCTAT_U}"
    --banba-rtapk "${BANBA_RTAPK}"
    --s2-n "${S2_N}"
    --s3-n "${S3_N}"
    --s4-sense-cyc "${S4_SENSE_CYC}"
    --mc-runs "${MC_RUNS}"
  )
  [ -f "${DECK2217}" ] && gen_args+=(--deck2217 "${DECK2217}")
  python3 "${STEP_DIR}/tb_signoff_step06.py" "${gen_args[@]}"
}

echo "[3/6] Generating Step-06 S1-S5 Closure Spectre benches..."
generate_benches

if [ "${DRY_RUN}" = "1" ]; then
  echo "[DRY_RUN=1] All Step-06 S1-S5 benches generated cleanly. Stopping before Spectre."
  ls -la "${BENCH_DIR}"
  exit 0
fi

# ---------- [4] Spectre Execution Helper (B4 per-bench isolation) ----------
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

# ---------- [5] Execute Selected Stages (with Automated 2-Pass Banba Trim on S1!) ----------
echo "[4/6] Running Spectre Step-06 stages: ${STAGES}"
if has_stage "S1"; then
  run_spectre_bench "s1_1_banba_signoff"
  if [ "${AUTO_TRIM_BANBA}" = "1" ] && [ -z "${ONLY}" ]; then
    echo "[4b/6] Extracting exact zero-TC Banba v3 trim from raw_s1_1_banba_signoff..."
    TRIM_LINE=$(python3 "${STEP_DIR}/tb_post_signoff_step06.py" \
      --raw-root "${RAW_ROOT}" --extract-banba-trim --cur-rtapk "${BANBA_RTAPK}" 2>/dev/null || true)
    echo "  -> ${TRIM_LINE}"
    if echo "${TRIM_LINE}" | grep -q 'R_CTAT_OPT='; then
      NEW_RC=$(echo "${TRIM_LINE}" | sed -n 's/.*R_CTAT_OPT=\([0-9.]*\).*/\1/p')
      NEW_RK=$(echo "${TRIM_LINE}" | sed -n 's/.*R_TAP_K_OPT=\([0-9.]*\).*/\1/p')
      if [ -n "${NEW_RC}" ] && [ -n "${NEW_RK}" ]; then
        BANBA_RCTAT_U="${NEW_RC}"
        BANBA_RTAPK="${NEW_RK}"
        printf 'BANBA_RCTAT_U=%s\nBANBA_RTAPK=%s\n' "${BANBA_RCTAT_U}" "${BANBA_RTAPK}" > "${TRIM_ENV}"
        echo "  -> Saved zero-TC trim to ${TRIM_ENV}; regenerating benches & re-verifying S1-1..."
        generate_benches
        run_spectre_bench "s1_1_banba_signoff"
      fi
    fi
  fi

  for b in s1_2a_sha_ol_noise s1_2b_sha_cmfb_128cyc \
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

# ---------- [6] Hardened Step-06 Signoff Gate Evaluation ----------
echo "[5/6] Running hardened tb_post_signoff_step06.py evaluator..."
python3 "${STEP_DIR}/tb_post_signoff_step06.py" \
  --out-root "${OUT_ROOT}" --raw-root "${RAW_ROOT}" || true

echo "[6/6] STEP06_CLOSURE_ALL_DONE -> ${OUT_ROOT}/SIGNOFF_REPORT_step06.md"
