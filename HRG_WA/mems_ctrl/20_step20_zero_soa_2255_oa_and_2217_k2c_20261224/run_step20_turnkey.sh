#!/bin/bash
# run_step20_turnkey.sh -- Zero-Ambiguity Turnkey Driver for Step-20 (2255 0-SOA + OA & 2217 K2c/K3-1)
#
# Modes (ZERO hand-editing, safe defaults DRY_RUN=1 APPLY_OA=0):
#   BATCH=0 (DRY_RUN=1 default) : Generate ALL Track-1 + Track-2 benches + K2c CSV/deck + static checks + OA DRY_RUN
#   BATCH=1 (DRY_RUN=0)         : Track-1 Fast 0-SOA Gate (4 benches: t20_1b/1c/1d/4) + Track-2 K2c/K3-1 (5 benches)
#   BATCH=2 (DRY_RUN=0)         : Track-1 5-Seed S5-2 + Full 21-Bench 2255 0-SOA Signoff Regression
#   BATCH=3 (DRY_RUN=0 APPLY_OA=1) : Apply tb_apply_2255_step20_oa.il to mypipe2255_v1 OA + re-export deck_2255v1_step20.scs
#   BATCH=4 (DRY_RUN=0 APPLY_OA=1) : Apply tb_fix_2217_k2c_oa.il to mypipe2217_b1 OA + re-export deck_2217_b1_step20.scs
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TB_ROOT="${TB_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb}"
PIPE_ROOT="${PIPE_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
STEP18_DIR="${STEP18_DIR:-${TB_ROOT}/step18_signoff}"
STEP18_BENCHES="${STEP18_BENCHES:-${TB_ROOT}/results/step18_signoff/benches}"
DECK2217_CUR="${DECK2217_CUR:-${TB_ROOT}/results/step15_signoff/deck_2217_b1_step15.scs}"
DECK2217_PMAP="${DECK2217_PMAP:-${PIPE_ROOT}/mypipe2217_tb/profile/deck_2217_pmap.scs}"

OUT_RES="${OUT_RES:-${TB_ROOT}/results/step20_signoff}"
OUT_BEN="${OUT_RES}/benches"
RAW_ROOT="${RAW_ROOT:-/tmp/gate_s20}"
SPECTRE_MT="${SPECTRE_MT:-8}"
BATCH="${BATCH:-0}"
DRY_RUN="${DRY_RUN:-1}"
APPLY_OA="${APPLY_OA:-0}"
PHASE1B_INPUT_SH="${PHASE1B_INPUT_SH:-0}"

if [ -f "${STEP18_DIR}/step18_env.sh" ]; then
  # shellcheck disable=SC1091
  source "${STEP18_DIR}/step18_env.sh"
fi

mkdir -p "${OUT_RES}" "${OUT_RES}/logs_34" "${OUT_RES}/csv_34" "${OUT_BEN}" "${RAW_ROOT}"

echo "=== [Step-20 Turnkey] BATCH=${BATCH} DRY_RUN=${DRY_RUN} APPLY_OA=${APPLY_OA} MT=${SPECTRE_MT} ==="

# Always generate / verify benches cleanly first (zero OA mutation)
python3 "${SCRIPT_DIR}/tb_step20_2255_gen.py" \
  --step18-benches "${STEP18_BENCHES}" \
  --out-dir "${OUT_BEN}" \
  --csv-dir "${OUT_RES}"

python3 "${SCRIPT_DIR}/tb_step20_2217_k2c_gen.py" \
  --deck2217-cur "${DECK2217_CUR}" \
  --deck2217-pmap "${DECK2217_PMAP}" \
  --out-dir "${OUT_BEN}"

# Static pre-flight guard: verify ZERO ENCODE width=(10u) and 100% checklimitdest=both!
python3 - <<PYEOF
from pathlib import Path
import re, sys
bdir = Path("${OUT_BEN}")
scs = list(bdir.glob("tb_*.scs")) + list((bdir / "benches_34").glob("tb_*.scs"))
bad_cl = [p.name for p in scs if "checklimitdest=both" not in p.read_text(encoding="utf-8", errors="replace")]
bad_enc = []
for p in scs:
    t = p.read_text(encoding="utf-8", errors="replace")
    m = re.search(r"(?ms)^subckt\s+ENCODE\b.*?^ends\s+ENCODE\b", t)
    if m and "width=(10u)" in m.group(0):
        bad_enc.append(p.name)
print(f"[PREFLIGHT] total_scs={len(scs)}, missing_checklimitdest={len(bad_cl)}, enc_10u_bug={len(bad_enc)}")
if bad_cl or bad_enc:
    print("FAIL:", bad_cl, bad_enc)
    sys.exit(1)
PYEOF

run_spectre_bench() {
  local tag="$1"
  local scs_path="$2"
  local log_path="$3"
  local raw_dir="${RAW_ROOT}/raw_${tag}"
  local t0 t1 rc
  mkdir -p "${raw_dir}"
  echo "[RUN] ${tag} -> ${log_path}"
  t0=$(date +%s)
  set +e
  spectre -64 "+mt=${SPECTRE_MT}" ++aps -format psfascii -raw "${raw_dir}" "=log" "${log_path}" "${scs_path}" > "${OUT_RES}/stdout_${tag}.txt" 2>&1
  rc=$?
  set -e
  t1=$(date +%s)
  local tail_line
  tail_line="$(grep -E 'spectre completes with' "${log_path}" | tail -n 1 || true)"
  echo "${tag} rc=${rc} secs=$((t1-t0)) ${tail_line}" | tee -a "${OUT_RES}/bench_rc_s20.txt"
}

if [ "${BATCH}" = "0" ] || [ "${DRY_RUN}" = "1" ]; then
  echo "[BATCH 0 / DRY_RUN=1] All benches & K2c CSV generated and preflight-verified. No Spectre/OA run executed."
  echo "  Next: DRY_RUN=0 BATCH=1 SPECTRE_MT=8 bash run_step20_turnkey.sh"
  exit 0
fi

if [ "${BATCH}" = "1" ]; then
  for tag in \
    t20_1b_s3_2_zero_soa_qfn32 \
    t20_1c_s2_1b_zero_soa_sw3p0 \
    t20_1d_s3_1_zero_soa_pwr \
    t20_4_mc200_sha_amp1_diag \
    k20_0a_top_dc_1p8v \
    k20_1a_bandgap_reg_3p3v \
    k20_1b_sh_bias_cmfb_3p3v \
    k20_1c_amp4_amp5_1p8v \
    k20_1d_core_opamps_1p8v
  do
    run_spectre_bench "${tag}" "${OUT_BEN}/tb_${tag}.scs" "${OUT_RES}/log_${tag}.txt"
  done
  python3 "${SCRIPT_DIR}/tb_post_step20_signoff.py" \
    --res-dir "${OUT_RES}" --raw-root "${RAW_ROOT}" \
    --out-md "${OUT_RES}/STEP20_SIGNOFF_AUDIT_REPORT.md" \
    --out-json "${OUT_RES}/step20_signoff_audit.json"
  exit 0
fi

if [ "${BATCH}" = "2" ]; then
  for i in 1 2 3 4 5; do
    tag="t20_3_trannoise_seed${i}"
    run_spectre_bench "${tag}" "${OUT_BEN}/tb_${tag}.scs" "${OUT_RES}/log_${tag}.txt"
  done
  for scs in "${OUT_BEN}"/benches_34/tb_*.scs; do
    bn="$(basename "${scs}" .scs)"
    tag="${bn#tb_}"
    run_spectre_bench "s34_${tag}" "${scs}" "${OUT_RES}/logs_34/log_${tag}.txt"
  done
  python3 "${SCRIPT_DIR}/tb_post_step20_signoff.py" \
    --res-dir "${OUT_RES}" --raw-root "${RAW_ROOT}" \
    --out-md "${OUT_RES}/STEP20_SIGNOFF_AUDIT_REPORT.md" \
    --out-json "${OUT_RES}/step20_signoff_audit.json"
  exit 0
fi

if [ "${BATCH}" = "3" ]; then
  if [ "${APPLY_OA}" != "1" ]; then
    echo "ERROR: BATCH=3 requires explicit APPLY_OA=1!" >&2
    exit 2
  fi
  TB_RUN="${PIPE_ROOT}/document/tb/tb_run.sh"
  FIX_LIB=mypipe2255_v1 DRY_RUN=0 CHECK_ALL=1 PHASE1B_INPUT_SH="${PHASE1B_INPUT_SH}" \
    bash "${TB_RUN}" "${SCRIPT_DIR}/tb_apply_2255_step20_oa.il" | tee "${OUT_RES}/log_oa_2255_step20.txt"
  EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2255_s20" \
    bash "${TB_RUN}" "${STEP18_DIR}/tb_export_netlists_step18.il" | tee "${OUT_RES}/log_export_2255_step20.txt"
  if [ -f "${RAW_ROOT}/nl_2255_s20/simproj_mypipe2255_v1/Top/spectre/schematic/netlist/netlist" ]; then
    cp -f "${RAW_ROOT}/nl_2255_s20/simproj_mypipe2255_v1/Top/spectre/schematic/netlist/netlist" "${OUT_RES}/deck_2255v1_step20_raw.scs"
  fi
  echo "[BATCH 3 DONE] mypipe2255_v1 OA patched & exported."
  exit 0
fi

if [ "${BATCH}" = "4" ]; then
  if [ "${APPLY_OA}" != "1" ]; then
    echo "ERROR: BATCH=4 requires explicit APPLY_OA=1!" >&2
    exit 2
  fi
  TB_RUN="${PIPE_ROOT}/document/tb/tb_run.sh"
  FIX_LIB=mypipe2217_b1 K2C_CSV="${OUT_BEN}/k2c_2217_restore_table.csv" DRY_RUN=0 CHECK_ALL=1 \
    bash "${TB_RUN}" "${SCRIPT_DIR}/tb_fix_2217_k2c_oa.il" | tee "${OUT_RES}/log_oa_2217_k2c_step20.txt"
  EXPORT_LIB=mypipe2217_b1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2217_s20" \
    bash "${TB_RUN}" "${STEP18_DIR}/tb_export_netlists_step18.il" | tee "${OUT_RES}/log_export_2217_step20.txt"
  echo "[BATCH 4 DONE] mypipe2217_b1 OA K2c patched & exported."
  exit 0
fi

echo "ERROR: Unknown BATCH=${BATCH} (valid: 0, 1, 2, 3, 4)" >&2
exit 2
