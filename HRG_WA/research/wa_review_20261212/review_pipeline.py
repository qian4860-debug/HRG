"""只读复核 Step04 本地回传、原始 OA 指纹和分时相位口径。默认仅用 Python 标准库。

运行 python review_pipeline.py > review_pipeline.json，或指定 --out 路径。
可选 --pdf 使用 pypdfium2 对本地专项文献去重并逐页检索。不会写入源目录。
本脚本不运行用户的 CAD 脚本，也不把台架观测推断为硅测性能。
"""
import argparse
import csv
import hashlib
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path


def fingerprint(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def rows(path):
    with path.open(encoding="utf-8-sig", newline="") as handle:
        return list(csv.DictReader(handle))


def check_oa(archive, old, study):
    # 校验首次迁移原件和原参考文件。v1、b1 的网表另行标识。
    entries = rows(archive / "research/mypipe_calibration_20261130/oa_module_audit.csv")
    summary = Counter()
    for rec in entries:
        lib = rec["library"]
        ref_parent = "LTC2217a" if "2217" in lib else "LTC2255_pipeline"
        ref_root = study / "techrevzwb" / ref_parent / lib.replace("mypipe", "LTC")
        for side, folder in [("reference", ref_root), ("migrated", old / "mypipe" / lib)]:
            view = rec["view"]
            f = folder / rec["cell"] / view / ("sch.oa" if view == "schematic" else "symbol.oa")
            status = "missing" if not f.is_file() else (
                "ok" if fingerprint(f) == rec[side + "_sha256"] else "mismatch")
            summary[f"{side}_{view}_{status}"] += 1
    return {"pairs": len(entries), "file_hashes": dict(sorted(summary.items()))}


def condition_number(count, samples_per_period):
    # 将时轴移至窗中心，只将正弦、余弦列作正交旋转。Gram 矩阵由一个
    # 2x2 的偶函数块和一个奇函数对角元组成，可直接求三个特征值。
    phi = [(i - (count - 1) / 2) * 2 * math.pi / samples_per_period for i in range(count)]
    c1 = math.fsum(math.cos(t) for t in phi)
    c2 = math.fsum(math.cos(t) ** 2 for t in phi)
    gap = math.hypot(count - c2, 2 * c1)
    ev = [(count + c2 - gap) / 2, (count + c2 + gap) / 2, count - c2]
    return round(math.sqrt(max(ev) / min(ev)), 6)


def logic_evidence(circuit):
    # 仅在回传连接确实吻合时套用此布尔化简。省略晶体管延迟，不能证明动态根因。
    checks = [
        r"X_rstb\s+\(RST\s+RSTB\s+VDD1! GND1!\)\s+SL_INV1",
        r"X_s1\s+\(S_IN RSTB Q\s+VDD1! GND1!\)\s+SL_NAND2",
        r"X_m1\s+\(M_IN SETB M_B\s+VDD1! GND1!\)\s+SL_NAND2",
        r"X_s1\s+\(S_IN SET\s+QB\s+VDD1! GND1!\)\s+SL_NOR2",
        r"X_s2\s+\(QB\s+Q\s+VDD1! GND1!\)\s+SL_INV2",
    ]
    if any(not re.search(pattern, circuit) for pattern in checks):
        raise ValueError("触发器网表已变，请先重读逻辑")
    # RST=1 时 RSTB=0。SET=0 且传输有效时，主级输出为非 D。
    q_reset = [int(not (sin and 0)) for sin in (0, 1)]
    q_transfer = []
    for d in (0, 1):
        master_b = not (d and 1)
        slave_b = not (master_b or 0)
        q_transfer.append(int(not slave_b))
    return {"DFF_R_Q_at_RST1_for_SIN_0_1": q_reset,
            "DFF_S_Q_at_SET0_for_D_0_1": q_transfer,
            "scope": "ideal logic only"}


def run(opts):
    study, old = opts.study, opts.old
    archive = opts.archive or study / "HRG/HRG_WA"
    base = old / "MEMS_md/mypipe2255_tb"
    scripts = base / "step04_signoff"
    results = base / "results/step04_signoff"
    benches = results / "benches"
    package = archive / "mems_ctrl/04_step04_signoff_s1s5_2255_2217_20261209"
    original = sorted(p for p in package.iterdir() if p.is_file())
    changed = [p.name for p in original if not (scripts / p.name).is_file()
               or fingerprint(p) != fingerprint(scripts / p.name)]
    key_files = [scripts / "ckt_sar11_full_180.scs", scripts / "tb_post_signoff_step04.py",
                 scripts / "va_hrg_piezo_afe_src_v2.va", scripts / "va_sar11_backend_v3.va",
                 results / "deck_2255v1_step04.scs", results / "deck_2217_b1_step04.scs",
                 results / "signoff_report_step04.json", results / "log_s1_2a_sha_ol_noise.txt",
                 *sorted(benches.glob("*.csv"))]
    out = {"scope": "Step04 archived results and offline counterfactuals, no CAD execution",
           "oa": check_oa(archive, old, study),
           "package_files": len(original), "server_files_changed_or_missing": changed,
           "sha256": {p.name: fingerprint(p) for p in key_files}}
    report = json.loads((results / "signoff_report_step04.json").read_text(encoding="utf-8"))
    logs = [p.read_text(encoding="utf-8", errors="replace") for p in sorted(results.glob("log_s*.txt"))]
    completion = [re.findall(r"spectre completes with (\d+) errors?, (\d+) warnings?", log)
                  for log in logs]
    if not all(completion):
        raise ValueError("存在未完结日志")
    out["spectre"] = {
        "logs": len(logs), "errors_sum": sum(int(v[-1][0]) for v in completion),
        "warnings_sum": sum(int(v[-1][1]) for v in completion),
        "logs_with_sqldb_warning": sum("SPECTRE-17237" in x for x in logs),
        "sqldb_files_returned": sum(1 for f in results.rglob("*sqldb*") if f.is_file()),
        "rows_unadjusted": dict(Counter(g["status"] for g in report["gates"])),
    }
    margins = {}
    txt = (results / "log_s1_2a_sha_ol_noise.txt").read_text(encoding="utf-8")
    for block in txt.split("Stability Analysis ")[1:]:
        value = re.search(r"Phase margin = ([+-]?[0-9.]+) Deg", block)
        if value:
            margins[block[1:].split("'")[0]] = float(value.group(1))
    out["stb_pm_deg"] = margins
    out["both_aux_meet_60deg"] = min(margins[k] for k in ("stb_a3", "stb_a4")) >= 60
    out["logic"] = logic_evidence((scripts / "ckt_sar11_full_180.scs").read_text(encoding="utf-8"))
    out["sar"] = {}
    for name in ["s1_4_sar11_full", "s3_1_full_xtor_top", "s3_2_full_xtor_pkg"]:
        data = rows(benches / (name + ".csv"))
        out["sar"][name] = {"rows": len(data), "unique_vin": len({float(t["vin_diff_V"]) for t in data}),
                            "done_high": sum(int(t["done"]) for t in data),
                            "code_values": sorted({int(t["sar_u12"]) for t in data})}
    out["counterfactual"] = {}
    for name in ["s2_1a_hybrid14_fft_mid", "s2_1b_hybrid14_fft_nyq", "s2_3_hybrid14_inl_dnl"]:
        data = rows(benches / (name + ".csv"))
        # 回传 CSV 的残差已经乘过 -1。使用同拍无附加噪声的假设，模拟后端
        # 切换到正极性、1 V 跨度、11 bit，不把此重组误作重跑电路的结论。
        v = [float(t["vres_diff_V"]) for t in data]
        codes = [int(t["code_s1"]) for t in data]
        stats = {"rows": len(v), "outside_half_volt": sum(abs(z) >= .5 for z in v),
                 "coarse_codes_seen": len(set(codes))}
        if "inl" in name:
            y = [512*(c-8) + max(-1024, min(1023, math.floor(0.5 - 2048*z))) for c, z in zip(codes, v)]
            dy = [r-l for l, r in zip(y, y[1:])]
            stats.update(first_transition_counts=dy[2], backward_over_one_count=sum(d < -1 for d in dy),
                         first_240_rows_backward_over_one=sum(d < -1 for d in dy[:239]))
        out["counterfactual"][name] = stats
    # 读取实际台架参数，计算相位参考原点错位及短窗拟合敏感度。
    bench = (benches / "tb_s4_1_hrg_tdm_fullchain.scs").read_text(encoding="utf-8")
    afe = next(line for line in bench.splitlines() if line.startswith("X_AFE "))
    pars = {k: float(v) for k, v in re.findall(r"(\w+)=([0-9.eE+-]+)", afe)}
    fs, fc = pars["fs"], pars["f_hrg"]
    sense = [t for t in rows(benches / "s4_1_hrg_tdm_fullchain.csv") if float(t["aux_V"]) >= .9]
    dt = float(sense[0]["time_s"]) - sum(pars[k] for k in ("warmup_cyc", "drive_cyc", "guard_cyc")) / fs
    n = round(fs / fc)
    out["phase"] = {"fs_Hz": fs, "carrier_Hz": fc, "samples_per_period": n,
                    "sense_count": len(sense), "evaluation_count": len(sense)-2,
                    "time_origin_delta_ns": round(1e9*dt, 6),
                    "equivalent_deg": round(dt*fc*360, 9),
                    "timing_budget_at_0p05deg_ns": round(1e9*0.05/(360*fc), 6),
                    "condition_2": {str(k): condition_number(k, n) for k in (len(sense)-2, 256, n)}}
    papers = sorted((study / "资料/全角陀螺/pipeline").glob("*.pdf"))
    unique = {fingerprint(p): p for p in papers}
    out["pdf"] = {"paths": len(papers), "byte_unique": len(unique)}
    if opts.pdf:
        import pypdfium2 as pdf
        page_count = 0
        hit = 0
        for path in unique.values():
            doc = pdf.PdfDocument(str(path))
            pages = []
            for i in range(len(doc)):
                page = doc[i]
                t = page.get_textpage()
                pages.append(t.get_text_bounded())
                t.close()
                page.close()
            doc.close()
            page_count += len(pages)
            hit += bool(re.search("memory effect|memory error|memory cancel|memory nonlinearity",
                                  " ".join(pages), re.I))
        out["pdf"].update(pages=page_count, memory_phrase_documents=hit)
    return out


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--study", type=Path, default=Path("G:/学习资料"))
    ap.add_argument("--old", type=Path, default=Path("G:/HRG_WA"))
    ap.add_argument("--archive", type=Path)
    ap.add_argument("--pdf", action="store_true")
    ap.add_argument("--out", type=Path)
    opts = ap.parse_args()
    payload = json.dumps(run(opts), ensure_ascii=False, indent=2) + "\n"
    if opts.out is not None:
        opts.out.write_bytes(payload.encode("utf-8"))
    else:
        sys.stdout.buffer.write(payload.encode("utf-8"))
