#!/usr/bin/env python3
r"""audit_step21_r22.py -- Round-22 Deep Forensic Audit of Step-21 Server Execution Results.

Penetrates EVERY single Step-21 log, CSV, JSON, and generated bench in:
  G:\HRG_WA\MEMS_md\aq_pipeline\mypipe\mypipe2255_tb\results\step21_signoff\
and writes permanent machine-readable evidence `step21_audit_r22.json`.
"""
import collections
import csv
import json
import math
import re
from pathlib import Path

RES = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline\mypipe\mypipe2255_tb\results\step21_signoff")
S20 = Path(r"G:\HRG_WA\MEMS_md\aq_pipeline\mypipe\mypipe2255_tb\results\step20_signoff")
OUT_JSON = Path(__file__).resolve().parent / "step21_audit_r22.json"

PAT_SOA = re.compile(
    r"WARNING\s+\(SPECTRE-410[56]\):\s*(\S+?):\s*Instance\s+`?([^,\s']+)'?,\s*"
    r"Expression\s+`([^']+)'\s+having\s+value\s+([-+0-9.eE]+)\s+has\s+exceeded\s+its\s+(upper|lower)\s+bound\s+`([^']+)'"
)
PAT_SOA_ALT = re.compile(
    r"WARNING\s+\(SPECTRE-410[56]\):\s*(\S+?):\s*([^\n]+)"
)


def parse_soa_log(path: Path) -> dict:
    if not path.is_file():
        return {"exists": False}
    by_key = collections.Counter()
    peak = {}
    samples = []
    total = 0
    # Stream line-by-line (ff log has 2.42M lines!)
    with path.open("r", encoding="utf-8", errors="replace") as f:
        for ln in f:
            if "SPECTRE-4105" not in ln and "SPECTRE-4106" not in ln:
                continue
            if "Assert will write" in ln or "checklimitdest" in ln:
                continue
            total += 1
            m = PAT_SOA.search(ln)
            if m:
                chk, inst, expr, val_s, side, lim_s = m.groups()
                val = float(val_s)
                lim = float(lim_s)
                key = f"{inst} | {expr} | {side}({lim_s})"
                by_key[key] += 1
                prev = peak.get(key)
                if prev is None or abs(val - lim) > abs(prev - lim):
                    peak[key] = val
                if len(samples) < 8:
                    samples.append(ln.strip()[:200])
            else:
                m2 = PAT_SOA_ALT.search(ln)
                key = m2.group(1) if m2 else "UNPARSED"
                by_key[key] += 1
                if len(samples) < 8:
                    samples.append(ln.strip()[:200])
    top = []
    for k, cnt in by_key.most_common(30):
        top.append({"key": k, "count": cnt, "peak_val": peak.get(k)})
    # Also group by top-2 hierarchy prefix
    by_hier = collections.Counter()
    for k, cnt in by_key.items():
        inst = k.split(" | ")[0]
        parts = inst.split(".")
        pref = ".".join(parts[:2]) if len(parts) >= 2 else inst
        by_hier[pref] += cnt
    return {
        "exists": True,
        "total_soa": total,
        "unique_keys": len(by_key),
        "top_keys": top,
        "by_hier": dict(by_hier.most_common(20)),
        "samples": samples,
    }


def _fft(vals):
    n = len(vals)
    mu = sum(vals) / n
    xc = [v - mu for v in vals]
    half = n // 2
    pwr = []
    for k in range(half + 1):
        re_s = sum(xc[j] * math.cos(2.0 * math.pi * k * j / n) for j in range(n))
        im_s = sum(-xc[j] * math.sin(2.0 * math.pi * k * j / n) for j in range(n))
        pwr.append((re_s * re_s + im_s * im_s) * (2.0 if 0 < k < half else 1.0))
    fb = max(range(1, half), key=lambda k: pwr[k])
    ps = pwr[fb]
    pnd = sum(pwr[k] for k in range(1, half + 1) if k != fb)
    sndr = 10.0 * math.log10(max(ps, 1e-30) / max(pnd, 1e-30))
    enob = (sndr - 1.76) / 6.02
    spur = max((pwr[k] for k in range(1, half + 1) if k != fb), default=1e-30)
    sfdr = 10.0 * math.log10(max(ps, 1e-30) / max(spur, 1e-30))
    rms = math.sqrt(max(pnd, 0.0)) / n
    # Top 5 harmonic/spur bins
    top_bins = sorted([(k, round(10.0 * math.log10(max(pwr[k], 1e-30) / max(ps, 1e-30)), 2))
                       for k in range(1, half + 1) if k != fb], key=lambda x: -x[1])[:5]
    return {"N": n, "fbin": fb, "SNDR_dB": round(sndr, 2), "ENOB": round(enob, 3), "SFDR_dB": round(sfdr, 2), "err_rms_LSB": round(rms, 3), "top_spurs_dBc": top_bins}


def decompose_s3_csv(csv_path: Path, n_fft: int = 64) -> dict:
    if not csv_path.is_file():
        return {"exists": False}
    rows = list(csv.DictReader(csv_path.open("r", encoding="utf-8", errors="replace")))
    tail = rows[-n_fft:]
    best = None
    best_s1k = None
    best_w = 552.5
    for s1k in ("code_s1_now", "code_s1"):
        if s1k not in tail[0]:
            continue
        s1 = [float(r[s1k]) for r in tail]
        sar = [0.5 * float(r["sar_wsum2"]) for r in tail]
        for w in [512.0 + 1.0 * j for j in range(85)]:
            m = _fft([w * a + b for a, b in zip(s1, sar)])
            if best is None or m["SNDR_dB"] > best["SNDR_dB"]:
                best, best_s1k, best_w = m, s1k, w
        for dw in [0.1 * j for j in range(-15, 16)]:
            w = best_w + dw
            m = _fft([w * a + b for a, b in zip(s1, sar)])
            if m["SNDR_dB"] > best["SNDR_dB"]:
                best, best_s1k, best_w = m, s1k, w
    s1 = [float(r[best_s1k]) for r in tail]
    sar = [0.5 * float(r["sar_wsum2"]) for r in tail]
    vres = [float(r["vres_diff_V"]) for r in tail]
    mx = sum(vres) / len(vres)
    my = sum(sar) / len(sar)
    gain = sum((a - mx) * (b - my) for a, b in zip(vres, sar)) / max(sum((a - mx) ** 2 for a in vres), 1e-30)
    inter = my - gain * mx
    vlsb = [gain * v + inter for v in vres]
    ana = _fft([best_w * a + b for a, b in zip(s1, vlsb)])
    sar_err = [a - b for a, b in zip(sar, vlsb)]
    sar_rms = math.sqrt(sum(e * e for e in sar_err) / len(sar_err))
    sar_max = max(abs(e) for e in sar_err)
    done_pct = 100.0 * sum(int(r.get("done", 1)) for r in tail) / len(tail)
    return {
        "n_rows": len(rows),
        "s1_key": best_s1k,
        "w_opt": round(best_w, 3),
        "done_pct": done_pct,
        "digital_adc": best,
        "analog_mdac_pre_sar": ana,
        "sar11_rms_LSB": round(sar_rms, 3),
        "sar11_max_LSB": round(sar_max, 3),
        "sar11_var_share_pct": round(100.0 * (sar_rms ** 2) / max(best["err_rms_LSB"] ** 2, 1e-12), 1),
    }


def main():
    report = {}
    # 1. Load official Step-21 server audit JSON
    aud_p = RES / "step21_signoff_audit.json"
    if aud_p.exists():
        report["server_step21_audit"] = json.loads(aud_p.read_text(encoding="utf-8", errors="replace"))

    # 2. Decompose t21_1d & t21_1b CSVs
    report["t21_1d_decomp"] = decompose_s3_csv(RES / "t21_1d_s3_1_zero_soa_pwr.csv")
    report["t21_1b_decomp"] = decompose_s3_csv(RES / "t21_1b_s3_2_zero_soa_qfn32.csv")

    # 3. Forensic SOA audit of ALL 5 failing benches_34 logs + k21_2a
    soa_targets = {
        "s5_1_pvt_ff_m40_1p98": RES / "logs_34" / "log_s5_1_pvt_ff_m40_1p98.txt",
        "s1_4_sar11_full_tran": RES / "logs_34" / "log_s1_4_sar11_full_tran.txt",
        "s1_1_banba_signoff": RES / "logs_34" / "log_s1_1_banba_signoff.txt",
        "s5_1_pvt_tt_27_1p80": RES / "logs_34" / "log_s5_1_pvt_tt_27_1p80.txt",
        "s5_1_pvt_sf_27_1p80": RES / "logs_34" / "log_s5_1_pvt_sf_27_1p80.txt",
        "s1_3b_stage1_129pt": RES / "logs_34" / "log_s1_3b_stage1_129pt.txt",
        "k21_2a_top_dual_domain_dc": RES / "log_k21_2a_top_dual_domain_dc.txt",
    }
    report["soa_forensics"] = {k: parse_soa_log(p) for k, p in soa_targets.items()}

    # 4. Also check ALL 20 logs_34 summary
    l34_sum = {}
    for lp in sorted((RES / "logs_34").glob("log_*.txt")):
        txt_head = lp.read_text(encoding="utf-8", errors="replace") if lp.stat().st_size < 5_000_000 else ""
        if txt_head:
            n_soa = sum(1 for ln in txt_head.splitlines()
                        if ("SPECTRE-4105" in ln or "SPECTRE-4106" in ln) and "Assert will write" not in ln)
            m_e = re.search(r"spectre completes with\s+(\d+)\s+errors", txt_head)
            err = int(m_e.group(1)) if m_e else -1
        else:
            n_soa = report["soa_forensics"].get(lp.stem.replace("log_", ""), {}).get("total_soa", -1)
            err = 0
        l34_sum[lp.name] = {"bytes": lp.stat().st_size, "err": err, "soa": n_soa}
    report["logs_34_summary"] = l34_sum

    # 5. Diff k20_1c vs k21_2b benches (why did AMP4 drop 12.61 -> -2.32 dB & AMP5 64.19 -> 44.59 dB?)
    k20_1c = S20 / "benches" / "tb_k20_1c_amp4_amp5_1p8v.scs"
    k21_2b = RES / "benches" / "tb_k21_2b_amp4_amp5_hiz_1p8v.scs"
    if k20_1c.exists() and k21_2b.exists():
        t20 = k20_1c.read_text(encoding="utf-8", errors="replace")
        t21 = k21_2b.read_text(encoding="utf-8", errors="replace")
        report["k20_1c_tail"] = t20[t20.rfind("\nends "):].splitlines()[1:]
        report["k21_2b_tail"] = t21[t21.rfind("\nends "):].splitlines()[1:]

    OUT_JSON.parent.mkdir(parents=True, exist_ok=True)
    OUT_JSON.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    print("WROTE:", OUT_JSON)
    print("\n=== T21_1D DECOMP ===")
    print(json.dumps(report["t21_1d_decomp"], indent=2))
    print("\n=== T21_1B DECOMP ===")
    print(json.dumps(report["t21_1b_decomp"], indent=2))
    print("\n=== SOA FORENSICS SUMMARY ===")
    for k, v in report["soa_forensics"].items():
        print(f"  [{k}] total={v.get('total_soa')} unique={v.get('unique_keys')} by_hier={v.get('by_hier')}")
        for tk in v.get("top_keys", [])[:8]:
            print(f"      {tk['count']:8d}x  peak={tk['peak_val']}  {tk['key']}")


if __name__ == "__main__":
    main()
