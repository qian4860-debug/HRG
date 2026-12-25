#!/bin/bash
# run_step22_turnkey.sh -- Zero-Ambiguity Turnkey Driver for Step-22
#   Track 1: mypipe2255_v1 Unconditional 0-SOA MVG-Sch Closure (S22-1..S22-5 + S21-B3b + SAR11_V9 + OA)
#   Track 2: mypipe2217_b1 Stage K3-3 (Restored AMP4/5, Mirror-Matched AMP18/13/12/16, VCM/VREF-Safe Dual-Domain + OA)
#   Visual : Mandatory Cadence Virtuoso OA Testbench Library `mypipe_tb_sch` (BATCH=TB_IMPORT)
#
# Built-in concurrency lock (/tmp/step22_turnkey.lock) prevents accidental double-launch!
#
# Modes (safe defaults: DRY_RUN=1 APPLY_OA=0 BATCH=0):
#   BATCH=0 (DRY_RUN=1)            : Generate all 29 Track-1 + 4 Track-2 benches + K3-3 dual-domain deck + preflight
#   BATCH=1 (DRY_RUN=0)            : Fast gate (t22_1b/1c/1d/4 + 6 previously-failing benches_34 + k22_1a/1d/2a/2b) + audit
#   BATCH=2 (DRY_RUN=0)            : 2255 Unconditional MVG-Sch closure (5-seed S5-2 + all 20 benches_34, /tmp safe) + audit
#   BATCH=3 (DRY_RUN=0 APPLY_OA=1) : Apply tb_apply_2255_step22_oa.il to mypipe2255_v1 OA + re-export
#   BATCH=4 (DRY_RUN=0 APPLY_OA=1) : Apply tb_fix_2217_k3_3_oa.il to mypipe2217_b1 OA (ALIB/VDD swap + 15 rebinds) + re-export
#   BATCH=TB_IMPORT (DRY_RUN=0)    : MANDATORY build of visual Cadence OA library `mypipe_tb_sch` (6 VA + 3 HierSch + 11 Visual TBs)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TB_ROOT="${TB_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe/mypipe2255_tb}"
PIPE_ROOT="${PIPE_ROOT:-/mnt/data/anqi/aq_pipeline/mypipe}"
STEP18_DIR="${STEP18_DIR:-${TB_ROOT}/step18_signoff}"
STEP18_BENCHES="${STEP18_BENCHES:-${TB_ROOT}/results/step18_signoff/benches}"
DECK2217_K2C="${DECK2217_K2C:-${TB_ROOT}/results/step20_signoff/benches/deck_2217_b1_k2c_step20.scs}"
SAR11_V9="${SAR11_V9:-${SCRIPT_DIR}/ckt_sar11_full_180_v9.scs}"

OUT_RES="${OUT_RES:-${TB_ROOT}/results/step22_signoff}"
OUT_BEN="${OUT_RES}/benches"
RAW_ROOT="${RAW_ROOT:-/tmp/gate_s22}"
SPECTRE_MT="${SPECTRE_MT:-8}"
BATCH="${BATCH:-0}"
DRY_RUN="${DRY_RUN:-1}"
APPLY_OA="${APPLY_OA:-0}"
PHASE1B_INPUT_SH="${PHASE1B_INPUT_SH:-0}"
CLEAN_BATCH2_RAW="${CLEAN_BATCH2_RAW:-1}"
LOCK_FILE="${LOCK_FILE:-/tmp/step22_turnkey.lock}"

if [ -f "${STEP18_DIR}/step18_env.sh" ]; then
  # shellcheck disable=SC1091
  source "${STEP18_DIR}/step18_env.sh"
fi

# Prevent accidental concurrent double-execution (Step-21 Batch-2 lesson!)
exec 9>"${LOCK_FILE}"
if ! flock -n 9; then
  echo "ERROR: Another run_step22_turnkey.sh instance holds ${LOCK_FILE}! Aborting duplicate launch." >&2
  exit 3
fi

mkdir -p "${OUT_RES}" "${OUT_RES}/logs_34" "${OUT_RES}/csv_34" "${OUT_BEN}" "${RAW_ROOT}"
echo "=== [Step-22 Turnkey] BATCH=${BATCH} DRY_RUN=${DRY_RUN} APPLY_OA=${APPLY_OA} MT=${SPECTRE_MT} ==="

if [ "${BATCH}" = "TB_IMPORT" ]; then
  PIPE_ROOT="${PIPE_ROOT}" STEP18_DIR="${STEP18_DIR}" OUT_RES="${OUT_RES}" \
  DRY_RUN="${DRY_RUN}" IMPORT_SPICEIN="${IMPORT_SPICEIN:-0}" \
    bash "${SCRIPT_DIR}/cadence_tb/import_cadence_tb.sh"
  exit 0
fi

# Always generate & preflight-verify all Track-1 + Track-2 benches (zero OA mutation)
python3 "${SCRIPT_DIR}/tb_step22_2255_gen.py" \
  --step18-benches "${STEP18_BENCHES}" \
  --sar11-v9 "${SAR11_V9}" \
  --out-dir "${OUT_BEN}" \
  --csv-dir "${OUT_RES}"

python3 "${SCRIPT_DIR}/tb_step22_2217_k3_3_gen.py" \
  --deck2217-k2c "${DECK2217_K2C}" \
  --out-dir "${OUT_BEN}"

# Static pre-flight guard across ALL 33 generated Step-22 benches
python3 - <<PYEOF
from pathlib import Path
import re, sys
bdir = Path("${OUT_BEN}")
scs = list(bdir.glob("tb_*.scs")) + list((bdir / "benches_34").glob("tb_*.scs"))
bad_cl = [p.name for p in scs if "checklimitdest=both" not in p.read_text(encoding="utf-8", errors="replace")]
bad_enc, bad_v9, bad_ff = [], [], []
for p in scs:
    t = p.read_text(encoding="utf-8", errors="replace")
    m = re.search(r"(?ms)^subckt\s+ENCODE\b.*?^ends\s+ENCODE\b", t)
    if m and ("width=(10u)" in m.group(0) or "C_M11D_DMP" not in m.group(0)):
        bad_enc.append(p.name)
    if "ckt_sar11_full_180_v7.scs" in t or "ckt_sar11_full_180_v8.scs" in t:
        bad_v9.append(p.name)
    if "pvt_ff" in p.name and "dc=1.980" in t:
        bad_ff.append(p.name)
t1c = (bdir / "tb_t22_1c_s2_1b_zero_soa_sw3p0.scs").read_text(encoding="utf-8")
bad_1c = "tr=80e-12" not in t1c
s11 = (bdir / "benches_34" / "tb_s1_1_banba_signoff.scs").read_text(encoding="utf-8")
bad_s11 = "alt_en0_ildh" not in s11
print(f"[PREFLIGHT] total_scs={len(scs)}, bad_cl={len(bad_cl)}, bad_enc={len(bad_enc)}, stale_sar={len(bad_v9)}, bad_ff198={len(bad_ff)}, bad_1c_tr={bad_1c}, bad_s11_sleep={bad_s11}")
if bad_cl or bad_enc or bad_v9 or bad_ff or bad_1c or bad_s11:
    print("FAIL:", bad_cl, bad_enc, bad_v9, bad_ff, bad_1c, bad_s11)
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
  echo "${tag} rc=${rc} secs=$((t1-t0)) ${tail_line}" | tee -a "${OUT_RES}/bench_rc_s22.txt"
}

if [ "${BATCH}" = "0" ] || [ "${DRY_RUN}" = "1" ]; then
  echo "[BATCH 0 / DRY_RUN=1] All 33 Step-22 benches & K3-3 dual-domain deck generated and preflight-verified."
  echo "  Next: DRY_RUN=0 BATCH=1 SPECTRE_MT=8 bash run_step22_turnkey.sh"
  exit 0
fi

if [ "${BATCH}" = "1" ]; then
  # 1) Track-1 Fast 4
  for tag in \
    t22_1d_s3_1_zero_soa_pwr \
    t22_1b_s3_2_zero_soa_qfn32 \
    t22_1c_s2_1b_zero_soa_sw3p0 \
    t22_4_pelgrom_mc200
  do
    run_spectre_bench "${tag}" "${OUT_BEN}/tb_${tag}.scs" "${OUT_RES}/log_${tag}.txt"
  done
  # 2) Targeted 6 previously-failing benches_34 (~3 min total -> proves ALL 5 SOA closures before Batch 2!)
  for tag in \
    s5_1_pvt_ff_m40_1p80 \
    s1_4_sar11_full_tran \
    s1_1_banba_signoff \
    s5_1_pvt_tt_27_1p80 \
    s5_1_pvt_sf_27_1p80 \
    s1_3b_stage1_129pt
  do
    run_spectre_bench "s34_${tag}" "${OUT_BEN}/benches_34/tb_${tag}.scs" "${OUT_RES}/logs_34/log_${tag}.txt"
    if [ "${CLEAN_BATCH2_RAW}" = "1" ]; then
      rm -rf "${RAW_ROOT}/raw_s34_${tag}" "${OUT_BEN}/benches_34"/*.ahdlSimDB "${SCRIPT_DIR}"/*.ahdlSimDB 2>/dev/null || true
    fi
  done
  # 3) Track-2 Stage K3-3 (4 benches)
  for tag in \
    k22_1a_bandgap_reg_trim_3p3v \
    k22_1d_core_opamps_mirror_1p8v \
    k22_2a_top_dual_domain_dc \
    k22_2b_amp4_amp5_hiz_1p8v
  do
    run_spectre_bench "${tag}" "${OUT_BEN}/tb_${tag}.scs" "${OUT_RES}/log_${tag}.txt"
  done
  python3 "${SCRIPT_DIR}/tb_post_step22_signoff.py" \
    --res-dir "${OUT_RES}" --raw-root "${RAW_ROOT}" \
    --out-md "${OUT_RES}/STEP22_SIGNOFF_AUDIT_REPORT.md" \
    --out-json "${OUT_RES}/step22_signoff_audit.json"
  exit 0
fi

if [ "${BATCH}" = "2" ]; then
  for i in 1 2 3 4 5; do
    tag="t22_3_trannoise_seed${i}"
    run_spectre_bench "${tag}" "${OUT_BEN}/tb_${tag}.scs" "${OUT_RES}/log_${tag}.txt"
    if [ "${CLEAN_BATCH2_RAW}" = "1" ]; then
      rm -rf "${RAW_ROOT}/raw_${tag}" "${OUT_BEN}"/*.ahdlSimDB "${SCRIPT_DIR}"/*.ahdlSimDB 2>/dev/null || true
    fi
  done
  for scs in "${OUT_BEN}"/benches_34/tb_*.scs; do
    bn="$(basename "${scs}" .scs)"
    tag="${bn#tb_}"
    run_spectre_bench "s34_${tag}" "${scs}" "${OUT_RES}/logs_34/log_${tag}.txt"
    if [ "${CLEAN_BATCH2_RAW}" = "1" ]; then
      rm -rf "${RAW_ROOT}/raw_s34_${tag}" "${OUT_BEN}/benches_34"/*.ahdlSimDB "${SCRIPT_DIR}"/*.ahdlSimDB 2>/dev/null || true
    fi
  done
  python3 "${SCRIPT_DIR}/tb_post_step22_signoff.py" \
    --res-dir "${OUT_RES}" --raw-root "${RAW_ROOT}" \
    --out-md "${OUT_RES}/STEP22_SIGNOFF_AUDIT_REPORT.md" \
    --out-json "${OUT_RES}/step22_signoff_audit.json"
  exit 0
fi

if [ "${BATCH}" = "3" ]; then
  if [ "${APPLY_OA}" != "1" ]; then
    echo "ERROR: BATCH=3 requires explicit APPLY_OA=1!" >&2
    exit 2
  fi
  TB_RUN="${PIPE_ROOT}/document/tb/tb_run.sh"
  FIX_LIB=mypipe2255_v1 DRY_RUN=0 CHECK_ALL=1 PHASE1B_INPUT_SH="${PHASE1B_INPUT_SH}" \
    bash "${TB_RUN}" "${SCRIPT_DIR}/tb_apply_2255_step22_oa.il" "APPLY_2255_STEP22_OA_DONE" 1200 "${OUT_RES}/log_oa_2255_step22.txt"
  tail -n 20 "${OUT_RES}/log_oa_2255_step22.txt" || true
  EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2255_s22" \
    bash "${TB_RUN}" "${STEP18_DIR}/tb_export_netlists_step18.il" "EXPORT_STEP18_DONE" 1200 "${OUT_RES}/log_export_2255_step22.txt"
  if [ -f "${RAW_ROOT}/nl_2255_s22/simproj_mypipe2255_v1/Top/spectre/schematic/netlist/netlist" ]; then
    cp -f "${RAW_ROOT}/nl_2255_s22/simproj_mypipe2255_v1/Top/spectre/schematic/netlist/netlist" "${OUT_RES}/deck_2255v1_step22_raw.scs"
  fi
  echo "[BATCH 3 DONE] mypipe2255_v1 OA Step-22 patched (M_WPD=0.255u + ENCODE 5 MIM + DAC1 5p0v) & exported."
  exit 0
fi

if [ "${BATCH}" = "4" ]; then
  if [ "${APPLY_OA}" != "1" ]; then
    echo "ERROR: BATCH=4 requires explicit APPLY_OA=1!" >&2
    exit 2
  fi
  TB_RUN="${PIPE_ROOT}/document/tb/tb_run.sh"
  FIX_LIB=mypipe2217_b1 DRY_RUN=0 CHECK_ALL=1 \
    bash "${TB_RUN}" "${SCRIPT_DIR}/tb_fix_2217_k3_3_oa.il" "FIX_2217_K3_3_OA_DONE" 1800 "${OUT_RES}/log_oa_2217_k3_3_step22.txt"
  tail -n 20 "${OUT_RES}/log_oa_2217_k3_3_step22.txt" || true
  EXPORT_LIB=mypipe2217_b1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2217_s22" \
    bash "${TB_RUN}" "${STEP18_DIR}/tb_export_netlists_step18.il" "EXPORT_STEP18_DONE" 1800 "${OUT_RES}/log_export_2217_step22.txt"
  if [ -f "${RAW_ROOT}/nl_2217_s22/simproj_mypipe2217_b1/Top/spectre/schematic/netlist/netlist" ]; then
    cp -f "${RAW_ROOT}/nl_2217_s22/simproj_mypipe2217_b1/Top/spectre/schematic/netlist/netlist" "${OUT_RES}/deck_2217_b1_step22_raw.scs"
  fi
  echo "[BATCH 4 DONE] mypipe2217_b1 OA K3-3 (ALIB/VDD inv_5p0v_s20/buf_5p0v_s20 + 15 rebinds) patched & exported."
  exit 0
fi

echo "ERROR: Unknown BATCH=${BATCH} (valid: 0, 1, 2, 3, 4, TB_IMPORT)" >&2
exit 2
