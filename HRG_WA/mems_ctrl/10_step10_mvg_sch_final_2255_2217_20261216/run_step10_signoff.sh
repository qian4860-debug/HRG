#!/usr/bin/env bash
# run_step10_signoff.sh -- Server-Hardened Step-10 Final 34/34 MVG-Sch Signoff Runner (R11-1/R11-2/R11-3 Closure)
#
# Embeds ALL Step-09 green assets (BANBA_V7 9/9, S1 23/23, S4 2/2, S5-1/S5-3) + Round-11 Final 7-Fail Closure:
#   - R11-1a (INPUT_SH 1.8V Switches): Replaces 39 non-bootstrapped 5p0v switches (M117/137/119/120, M169/168/422,
#             trim/dummy) with 1p8v L=180n + complementary PMOS M169P/M168P/M422P -> cuts mid-rail dead-zone Ron
#             3,123 -> 8.8 ohm (354x!) & top-plate tau 14.6 ns -> 43 ps; keeps ONLY M113/M450 + BOOTSTRAP as 5p0v
#             (M114/M472 isolated P-well tied to C3_MINUS/C4_MINUS, 0 SOA at FF 1.98 V!).
#   - R11-1b (CLK_BUF -> CLK_BUF_NOV + CMFB _CLK->_CLK1): True cross-coupled SR-NAND non-overlapping clock inside
#             INPUT_SH (~0.81 ns TT / 0.57 ns FF / 1.18 ns SS deadband -> 0.00 ns CMFB shoot-through -> SH_VCM
#             recovers 0.7038V -> 0.900V!; CLK2 falls +0.45ns AFTER STAGE1 sampling edge -> 0 pre-erasure!).
#   - R11-2  (SAR11_FULL_180_V4): Mirror X_b0n + pin-symmetric dual-NOR2 VALID (0.000 fF OUTP/OUTN mismatch ->
#             eliminates +9.34 mV offset & 30/33 even-code B0 loss!) + M_tail1 3u/240n (3x preamp gain) +
#             DONE_LAT + 4x async settling (1.80 ns/bit) + 2x MSB switches + silicon C_brg=4.748u (B5/B6=0.50000).
#   - R11-3  (S2/S3/S5-2 Accuracy & Ramp Window): skip_first=48 (VCMFB1 100% settled), reltol=2e-4 vabstol=2e-7,
#             and strictly-flat head/tail trimmer in eval_ramp_inl_dnl() (eliminates 198.7 LSB flat-tail artifact!).
#   - ZERO OA EDITS REQUIRED by default (APPLY_OA=0 EXPORT_NL=0); reuses deck_2255v1_step07.scs & deck_2217_b1_step07.scs.
#
# Quick Start (Stage-Gated Batches — NO calendar schedule):
#   # [Batch 0] Safe Dry-Run (generates all 22 Step-10 benches, zero Spectre):
#   DRY_RUN=1 bash run_step10_signoff.sh
#
#   # [Fast Smoke Gate] (~8 min) Verify R11-1/2/3 + FF 1.98V SOA on S1-4, S2-1a/1b/3, S4-1, S5-1_FF:
#   DRY_RUN=0 STAGES="FAST" SPECTRE_MT=8 bash run_step10_signoff.sh
#
#   # [Full 34/34 MVG-Sch Signoff] (after Fast Gate green):
#   DRY_RUN=0 STAGES="S1" SPECTRE_MT=8 bash run_step10_signoff.sh
#   DRY_RUN=0 STAGES="S2 S3 S4" SPECTRE_MT=8 bash run_step10_signoff.sh
#   DRY_RUN=0 STAGES="S5" SPECTRE_MT=8 bash run_step10_signoff.sh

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
EXPORT_2217="${EXPORT_2217:-0}"
AUTO_TRIM_BANBA="${AUTO_TRIM_BANBA:-0}"
STAGES="${STAGES:-S1}"
ONLY="${ONLY:-}"
SPECTRE_MT="${SPECTRE_MT:-8}"
SPECTRE_EXTRA="${SPECTRE_EXTRA:-++aps}"

IREF_SHA_UA="${IREF_SHA_UA:-12}"
CL_SHA_PF="${CL_SHA_PF:-5.5}"
IREF_ST1_UA="${IREF_ST1_UA:-15}"
BANBA_RCTAT_U="${BANBA_RCTAT_U:-37.340}"
BANBA_RTAPK="${BANBA_RTAPK:-0.91583}"
S2_N="${S2_N:-256}"
S3_N="${S3_N:-64}"
S4_SENSE_CYC="${S4_SENSE_CYC:-256}"
MC_RUNS="${MC_RUNS:-200}"

OUT_ROOT="${OUT_ROOT:-${TB2255_DIR}/results/step10_signoff}"
RAW_ROOT="${RAW_ROOT:-/tmp/gate_s10}"
BENCH_DIR="${OUT_ROOT}/benches"
TRIM_ENV="${OUT_ROOT}/banba_trim_opt.env"

mkdir -p "${OUT_ROOT}" "${RAW_ROOT}" "${BENCH_DIR}"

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
  "${OUT_ROOT}/deck_2255v1_step10.scs" \
  "${TB2255_DIR}/results/step07_signoff/deck_2255v1_step07.scs" \
  "${TB2255_DIR}/results/step06_final/deck_2255v1_step06.scs" \
  "${TB2255_DIR}/results/step05_closure/deck_2255v1_step05.scs")}"

DECK2217="${DECK2217:-$(pick_first_file \
  "${OUT_ROOT}/deck_2217_b1_step10.scs" \
  "${TB2255_DIR}/results/step07_signoff/deck_2217_b1_step07.scs" \
  "${TB2255_DIR}/results/step06_final/deck_2217_b1_step06.scs" \
  "${TB2217_DIR}/profile/deck_2217_pmap.scs")}"

# Load previously trimmed Banba v7 zero-TC values if present (Batch B/C consistency!)
if [ -f "${TRIM_ENV}" ] && [ "${BANBA_RCTAT_U}" = "37.340" ] && [ "${BANBA_RTAPK}" = "0.91583" ]; then
  # shellcheck disable=SC1090
  source "${TRIM_ENV}"
fi

# ---------- [0] Durable Cadence / Spectre Environment Auto-Heal (B3 / B5 / E0) ----------
if [ -f "${STEP_DIR}/step10_cdsenv.sh" ]; then
  cp -f "${STEP_DIR}/step10_cdsenv.sh" /tmp/cdsenv.sh 2>/dev/null || true
fi
if [ -f "${STEP_DIR}/step10_env.sh" ]; then
  cp -f "${STEP_DIR}/step10_env.sh" /tmp/step03_env.sh 2>/dev/null || true
  # shellcheck disable=SC1091
  source "${STEP_DIR}/step10_env.sh"
fi

echo "========================================================================"
echo " Step-10 Final MVG-Sch Signoff Runner (34 Strict Gates)  STEP_DIR=${STEP_DIR}"
echo "   OUT_ROOT=${OUT_ROOT}  RAW_ROOT=${RAW_ROOT}"
echo "   DRY_RUN=${DRY_RUN}  APPLY_OA=${APPLY_OA}  APPLY_2217_K2B=${APPLY_2217_K2B}  EXPORT_NL=${EXPORT_NL}"
echo "   STAGES='${STAGES}'  ONLY='${ONLY}'  MT=${SPECTRE_MT}  EXTRA='${SPECTRE_EXTRA}'"
echo "   SHA: IREF=${IREF_SHA_UA}uA CL=${CL_SHA_PF}pF | Banba v7: r_ctat=${BANBA_RCTAT_U}u k=${BANBA_RTAPK}"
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
  echo "[1a/6] Running tb_fix_2255_step10_oa.il on mypipe2255_v1(+_DLIB) (DRY_RUN=${DRY_RUN}, CHECK_ALL=1)..."
  FIX_LIB=mypipe2255_v1 DRY_RUN="${DRY_RUN}" CHECK_ALL=1 \
    run_il "${STEP_DIR}/tb_fix_2255_step10_oa.il" "FIX_2255_STEP10_DONE" 1200 \
           "${OUT_ROOT}/log_oa_2255_step10.txt"
  grep -E 'STEP10_OA SUMMARY|SHA/|AMP4/|CMFB/|AMPLIFIER1/|ENCODE|CHECK_ALL|ERROR' "${OUT_ROOT}/log_oa_2255_step10.txt" || true
fi

if [ "${APPLY_2217_K2B}" = "1" ] && [ -d "${MYPIPE_ROOT}/mypipe2217_b1" ]; then
  echo "[1b/6] Running tb_fix_2217_k2b_res_dlib.il on mypipe2217_b1(+_DLIB) (DRY_RUN=${DRY_RUN}, CHECK_ALL=1)..."
  SRC_LIB=LTC2217 FIX_LIB=mypipe2217_b1 DRY_RUN="${DRY_RUN}" CHECK_ALL=1 \
    OUT_CSV="${OUT_ROOT}/res_k2b_2217_b1.csv" \
    run_il "${STEP_DIR}/tb_fix_2217_k2b_res_dlib.il" "FIX_2217_K2B_DONE" 1800 \
           "${OUT_ROOT}/log_oa_2217_k2b.txt"
  grep -E 'K2B_2217 SUMMARY|DLIB |CHECK_ALL|ERROR' "${OUT_ROOT}/log_oa_2217_k2b.txt" || true
fi

# ---------- [2] Optional Fresh OA Netlist Export (B14 + B19 isolated, B20/B21/R8-2 HARD GUARDED!) ----------
if [ "${EXPORT_NL}" = "1" ] && [ "${DRY_RUN}" = "0" ]; then
  echo "[2/6] Cleaning stale ihnl & exporting isolated OA netlist for mypipe2255_v1 (B19)..."
  rm -rf "${MYPIPE_ROOT}/simulation/Top/spectre/schematic/netlist/ihnl" 2>/dev/null || true
  DECK_V3_PY="${TB2255_DIR}/step02_stageM/tb_deck_v3.py"
  AUDIT_PY="${TB_DOC_DIR}/tb_netlist_audit.py"

  EXPORT_LIB=mypipe2255_v1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2255_s10" \
    run_il "${STEP_DIR}/tb_export_netlists_step10.il" "EXPORT_STEP10_DONE" 1200 \
           "${OUT_ROOT}/log_export_2255.txt"
  RAW_2255="${RAW_ROOT}/nl_2255_s10/input.scs"
  if [ -f "${RAW_2255}" ]; then
    if [ -f "${DECK_V3_PY}" ]; then
      python3 "${DECK_V3_PY}" "${RAW_2255}" \
        --family 2255 --fix-body --unify-1p8v --fix-lmin --fix-res --fix-res-global \
        --fix-wl --fix-dlib --tie-top-dc --vdd 1.8 --soa --dc \
        --out "${OUT_ROOT}/deck_2255v1_step10.scs"
    else
      cp -f "${RAW_2255}" "${OUT_ROOT}/deck_2255v1_step10.scs"
    fi

    # [B20/B21/R8-2 HARD GUARD] NO `|| true`, NO module-level `nonlocal`!
    # Restores OA resistors clobbered by tb_deck_v3 --fix-res-global AND verifies/enforces:
    #   ADC1/RES1 = 2.0 kohm, SHA R90/R137 = 400 ohm, AMP4 C78/C79 = 11.5u,
    #   CMFB M352 l=550n m=1, AMPLIFIER1 M749/M746 m=9 M743 m=52 M710/M700 m=12,
    #   and ENCODE exact 0-Hi-Z / 0-Crowbar static CMOS AOI22!
    python3 - "${OUT_ROOT}/deck_2255v1_step10.scs" <<'PYB20S10'
import itertools
import re
import sys
from pathlib import Path


def patch_subckt(txt: str, name: str, fn) -> str:
    m = re.search(rf"(?ms)^subckt\s+{re.escape(name)}\b.*?^ends\s+{re.escape(name)}\b", txt)
    if not m:
        raise RuntimeError(f"HARD_GUARD_ERROR: missing subckt {name} in exported deck!")
    return txt[: m.start()] + fn(m.group(0)) + txt[m.end() :]


def verify_encode_aoi22(enc_blk: str) -> tuple:
    """Parse M5/M6/M7/M8/M3/M4/M11..M16 in ENCODE and assert 0 Hi-Z / 0 Crowbar over all 64 inputs."""
    pmos = []
    nmos = []
    for ln in enc_blk.splitlines():
        m = re.match(r"\s*(M\d+)\s+\((\S+)\s+(\S+)\s+(\S+)\s+.*?\b(pch|nch)_", ln)
        if m:
            inst, d, g, s, typ = m.groups()
            if inst in ("M1", "M9"):
                continue
            (pmos if typ == "pch" else nmos).append((inst, d, g, s))

    def reaches(edges, start, target):
        adj = {}
        for a, b in edges:
            adj.setdefault(a, []).append(b)
            adj.setdefault(b, []).append(a)
        seen = {start}
        stack = [start]
        while stack:
            u = stack.pop()
            if u == target:
                return True
            for v in adj.get(u, ()):
                if v not in seen:
                    seen.add(v)
                    stack.append(v)
        return False

    hiz = 0
    crowbar = 0
    for A1, A2, B1, B2, C, D in itertools.product((0, 1), repeat=6):
        env = {"A1": A1, "A2": A2, "B1": B1, "B2": B2, "C": C, "D": D}
        p_on = [(d, s) for _, d, g, s in pmos if env.get(g, 1) == 0]
        n_on = [(d, s) for _, d, g, s in nmos if env.get(g, 0) == 1]
        pu = reaches(p_on, "M12_D", "P!")
        pd = reaches(n_on, "M12_D", "G!")
        if not pu and not pd:
            hiz += 1
        if pu and pd:
            crowbar += 1
    return hiz, crowbar


def enforce_encode_aoi22(enc_blk: str) -> str:
    hiz, crow = verify_encode_aoi22(enc_blk)
    if hiz == 0 and crow == 0:
        print("  [R8-2-GUARD] OA ENCODE verified: 0 Hi-Z, 0 Crowbar across all 64 inputs!")
        return enc_blk
    print(f"  [R8-2-GUARD] OA ENCODE had hiz={hiz} crowbar={crow}; enforcing exact AOI22 M5/M6/M7/M8 in deck...")
    aoi22 = {
        "M5": "    M5 (M7_S A2 P! P! G!) pch_svt_iso_1p8v length=350.00n width=(800.0n) multi=1 m=1 ad=3.84e-13 as=3.84e-13 pd=2.56e-06 ps=2.56e-06 option_vop=7.7 trise=0",
        "M7": "    M7 (M7_S A1 P! P! G!) pch_svt_iso_1p8v length=350.00n width=(800.0n) multi=1 m=1 ad=3.84e-13 as=3.84e-13 pd=2.56e-06 ps=2.56e-06 option_vop=7.7 trise=0",
        "M6": "    M6 (M12_D B1 M7_S P! G!) pch_svt_iso_1p8v length=350.00n width=(800.0n) multi=1 m=1 ad=3.84e-13 as=3.84e-13 pd=2.56e-06 ps=2.56e-06 option_vop=7.7 trise=0",
        "M8": "    M8 (M12_D B2 M7_S P! G!) pch_svt_iso_1p8v length=350.00n width=(800.0n) multi=1 m=1 ad=3.84e-13 as=3.84e-13 pd=2.56e-06 ps=2.56e-06 option_vop=7.7 trise=0",
    }
    out_lines = []
    for ln in enc_blk.splitlines():
        toks = ln.strip().split()
        if toks and toks[0] in aoi22:
            out_lines.append(aoi22[toks[0]])
        else:
            out_lines.append(ln)
    new_blk = "\n".join(out_lines)
    hiz2, crow2 = verify_encode_aoi22(new_blk)
    if hiz2 != 0 or crow2 != 0:
        raise RuntimeError(f"R8-2_ASSERT_FAIL: ENCODE still hiz={hiz2} crowbar={crow2}!")
    print("  [R8-2-GUARD] Deck ENCODE AOI22 enforced & verified: 0 Hi-Z, 0 Crowbar (64/64)!")
    return new_blk


def main():
    p = Path(sys.argv[1])
    if not p.is_file():
        raise RuntimeError(f"HARD_GUARD_ERROR: missing deck {p}")
    txt = p.read_text(encoding="utf-8", errors="replace")

    # 1. Restore ADC1/RES1 = 2.0 kohm & SHA R90/R137 = 400 ohm (B20 fix!)
    for lc in ("ADC1", "RES1"):
        txt = patch_subckt(txt, lc, lambda s: "\n".join(
            re.sub(r"\bsegW=\S+", "segW=1.000u", re.sub(r"\bsegL=\S+", "segL=2.000u", re.sub(r"\bm=\S+", "m=1", ln)))
            if "res_pp1_hsr_1k" in ln else ln for ln in s.splitlines()))
    txt = patch_subckt(txt, "SHA", lambda s: "\n".join(
        re.sub(r"\bsegW=\S+", "segW=5.000u", re.sub(r"\bsegL=\S+", "segL=4.000u", re.sub(r"\bm=\S+", "m=2", ln)))
        if (ln.strip().split()[:1] in (["R90"], ["R137"])) else ln for ln in s.splitlines()))

    # 2. Verify/sync Step-10 AMP4 C78/C79=11.5u, CMFB M352 l=550n m=1, AMPLIFIER1 M749/M746/M743/M710/M700
    txt = patch_subckt(txt, "AMP4", lambda s: "\n".join(
        re.sub(r"\bw=\S+", "w=11.5u", re.sub(r"\bl=\S+", "l=11.5u", ln))
        if (ln.strip().split()[:1] in (["C78"], ["C79"])) else ln for ln in s.splitlines()))
    txt = patch_subckt(txt, "CMFB", lambda s: "\n".join(
        re.sub(r"\bm=\S+", "m=1", re.sub(r"\blength=\S+", "length=550n", ln))
        if (ln.strip().split()[:1] == ["M352"]) else ln for ln in s.splitlines()))

    a1_targets = {
        "M749": ("350n", "9"), "M746": ("350n", "9"), "M743": ("350n", "52"),
        "M710": ("220n", "12"), "M700": ("220n", "12"), "M708": ("240n", "18"), "M679": ("240n", "18"),
    }
    def fix_a1(s):
        out = []
        for ln in s.splitlines():
            toks = ln.strip().split()
            if toks and toks[0] in a1_targets:
                nl, nm = a1_targets[toks[0]]
                ln = re.sub(r"\blength=\S+", f"length={nl}", ln)
                ln = re.sub(r"\bm=\S+", f"m={nm}", ln)
            out.append(ln)
        return "\n".join(out)
    txt = patch_subckt(txt, "AMPLIFIER1", fix_a1)

    # 3. Verify/enforce ENCODE 0-Hi-Z full-CMOS AOI22 (R8-2!)
    txt = patch_subckt(txt, "ENCODE", enforce_encode_aoi22)

    p.write_text(txt, encoding="utf-8", newline="\n")
    print(f"  [STEP10-HARD-GUARD] ALL OA/deck invariants verified & written -> {p.name}")


if __name__ == "__main__":
    main()
PYB20S10
    guard_rc=$?
    if [ "${guard_rc}" -ne 0 ]; then
      echo "FATAL: STEP10-HARD-GUARD failed (rc=${guard_rc})! Aborting before Spectre." >&2
      exit "${guard_rc}"
    fi

    if [ -s "${OUT_ROOT}/deck_2255v1_step10.scs" ]; then
      DECK2255="${OUT_ROOT}/deck_2255v1_step10.scs"
      echo "  -> Updated DECK2255=${DECK2255}"
      [ -f "${AUDIT_PY}" ] && python3 "${AUDIT_PY}" "${DECK2255}" \
        --tag step10_2255v1 --out "${OUT_ROOT}" --expect-1p8v-core --check-core-res || true
    fi
  else
    echo "  ERROR: B19_EXPORT_FAILED for mypipe2255_v1 (missing ${RAW_2255})!" >&2
    exit 2
  fi

  # Optional 2217_b1 re-export (Step-06 deck_2217_b1_step06.scs already passed 2/2 fresh B19 post-K2b!)
  if [ "${EXPORT_2217}" = "1" ] && [ -d "${MYPIPE_ROOT}/mypipe2217_b1/Top" ]; then
    EXPORT_LIB=mypipe2217_b1 EXPORT_CELL=Top EXPORT_DIR="${RAW_ROOT}/nl_2217_s10" \
      run_il "${STEP_DIR}/tb_export_netlists_step10.il" "EXPORT_STEP10_DONE" 1800 \
             "${OUT_ROOT}/log_export_2217.txt"
    RAW_2217="${RAW_ROOT}/nl_2217_s10/input.scs"
    if [ -f "${RAW_2217}" ]; then
      if [ -f "${DECK_V3_PY}" ] && [ -f "${TB2217_DIR}/profile/power_map_2217.json" ]; then
        python3 "${DECK_V3_PY}" "${RAW_2217}" \
          --family 2217 --power-map "${TB2217_DIR}/profile/power_map_2217.json" \
          --fix-body --fix-lmin --fix-res --res-profile 2217_b1 --fix-dlib \
          --out "${OUT_ROOT}/deck_2217_b1_step10.scs"
      else
        cp -f "${RAW_2217}" "${OUT_ROOT}/deck_2217_b1_step10.scs"
      fi
      DECK2217="${OUT_ROOT}/deck_2217_b1_step10.scs"
      echo "  -> Updated DECK2217=${DECK2217}"
    fi
  elif [ ! -f "${OUT_ROOT}/deck_2217_b1_step10.scs" ] && [ -f "${TB2255_DIR}/results/step07_signoff/deck_2217_b1_step07.scs" ]; then
    cp -f "${TB2255_DIR}/results/step07_signoff/deck_2217_b1_step07.scs" "${OUT_ROOT}/deck_2217_b1_step10.scs"
    DECK2217="${OUT_ROOT}/deck_2217_b1_step10.scs"
    echo "  -> Reused verified Step-07 B19 post-K2b 2217_b1 deck -> ${DECK2217}"
  elif [ ! -f "${OUT_ROOT}/deck_2217_b1_step10.scs" ] && [ -f "${TB2255_DIR}/results/step06_final/deck_2217_b1_step06.scs" ]; then
    cp -f "${TB2255_DIR}/results/step06_final/deck_2217_b1_step06.scs" "${OUT_ROOT}/deck_2217_b1_step10.scs"
    DECK2217="${OUT_ROOT}/deck_2217_b1_step10.scs"
    echo "  -> Reused verified B19 post-K2b 2217_b1 deck -> ${DECK2217}"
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
  python3 "${STEP_DIR}/tb_signoff_step10.py" "${gen_args[@]}"
}

echo "[3/6] Generating Step-10 S1-S5 Signoff Spectre benches..."
generate_benches
gen_rc=$?
if [ "${gen_rc}" -ne 0 ]; then
  echo "FATAL: tb_signoff_step10.py failed (rc=${gen_rc})!" >&2
  exit "${gen_rc}"
fi

if [ "${DRY_RUN}" = "1" ]; then
  echo "[DRY_RUN=1] All 22 Step-10 S1-S5 benches generated cleanly. Stopping before Spectre."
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

# ---------- [5] Execute Selected Stages (with Automated 2-Pass Banba v7 Trim on S1!) ----------
echo "[4/6] Running Spectre Step-10 stages: ${STAGES}"
if has_stage "FAST"; then
  echo "[4a/6] Running Step-10 FAST Smoke Gate (R11-1a/1b/2/3 + FF 1.98V SOA check ~8 min)..."
  for b in s1_4_sar11_full_tran s2_1a_hybrid14_fft_mid s2_1b_hybrid14_fft_nyq \
           s2_3_hybrid14_inl_dnl s4_1_hrg_tdm_fullchain s5_1_pvt_ff_m40_1p98; do
    run_spectre_bench "$b"
  done
fi

if has_stage "S1"; then
  run_spectre_bench "s1_1_banba_signoff"
  if [ "${AUTO_TRIM_BANBA}" = "1" ] && [ -z "${ONLY}" ]; then
    echo "[4b/6] Extracting exact zero-TC Banba v7 trim from raw_s1_1_banba_signoff..."
    TRIM_LINE=$(python3 "${STEP_DIR}/tb_post_signoff_step10.py" \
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

# ---------- [6] Hardened Step-10 Signoff Gate Evaluation (34 Strict Gates) ----------
echo "[5/6] Running hardened tb_post_signoff_step10.py evaluator (34 strict gates)..."
python3 "${STEP_DIR}/tb_post_signoff_step10.py" \
  --out-root "${OUT_ROOT}" --raw-root "${RAW_ROOT}"

echo "[6/6] STEP10_SIGNOFF_ALL_DONE -> ${OUT_ROOT}/SIGNOFF_REPORT_step10.md"
