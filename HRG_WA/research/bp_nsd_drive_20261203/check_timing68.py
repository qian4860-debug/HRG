"""第68号统一复算。对所有试验臂从四倍角重建因果速率和方向，并逐例回归第66号历史。"""

import argparse
import hashlib
import json
import math
from pathlib import Path
import sys

import numpy as np


EPOCHS = {"last_second": 5100, "seconds_1_to_4": 1700}
TRUTHS = {"static": 0, "positive": .01, "negative": -.01}
COMPARISONS = [
    ("static12", "ef12_exact"),
    ("static12", "ef12_shift"),
    ("static12", "static12_dither"),
    ("static12", "ef12_shift_dither"),
    ("static12_dither", "ef12_shift_dither"),
    ("ef12_exact", "ef12_shift"),
    ("ef12_shift", "ef12_shift_dither"),
]


def read(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def check(x, y, tol=0):
    np.testing.assert_allclose(x, y, rtol=0, atol=tol, equal_nan=True)


def previous_records(folder, common):
    """主种子有三节点、两种码宽和驱动投影；补充种子有每帧数字相位。二者都核对方向与均值。"""
    trace = read(folder/"timing66_trace.json")
    extra = read(folder/"timing66_seed_repeat.json")
    scores = read(folder/"timing66_seed_score.json")
    records = {}
    for rec in scores["rows"]:
        key = rec["rep"]+1, rec["beta_deg"], rec["truth_mrad_s"], rec["bits"]
        assert key not in records
        records[key] = rec
    for pair in trace["pairs"]:
        data = common.read_frames(folder/pair["csv"])
        for bits in (14,16):
            pre = f"b{bits}_"
            rec = records[1,pair["beta_deg"],pair["speed_mrad_s"],bits]
            rec["phase"] = data[pre+"digital_az4_rad"]
            rec["rates"] = common.cols(data,pre,("r80","r240","r480"))
            rec["direction"] = data[pre+"d480_5"]
            # 第66号每帧误差已经投影到 X/Y 的 cos/sin 分量。按第68号的 cos/sin 行、X/Y 列重排。
            iq = common.iq(data,pre+"err_iq_V_").transpose(0,2,1)
            rec["coherent"] = 1e6*iq.mean(axis=0)
            rec["carrier"] = 1e6*np.sqrt(np.mean(np.sum(iq**2,axis=1)))
            rec["broadband"] = 1e6*np.sqrt(np.mean(common.cols(data,pre+"rms_err_V_",("x","y"))**2))
    for item in extra["rows"]:
        rec = records[item["rep"]+1,item["beta_deg"],item["truth_mrad_s"],item["bits"]]
        rec["phase"] = np.asarray(item["phase_rad"])
    assert len(records)==36 and all(len(r["phase"])==6800 for r in records.values())
    return records, trace, scores["seeds"]


def epoch_stats(truth, rates, d):
    # 所有可评分帧都进入分母。非零真值用同向/反向/待确认，零真值统计任何非零发布。
    assert np.isfinite(rates).all() and np.isin(d,[-1,0,1]).all()
    n = len(d)
    cnt = np.bincount(d.astype(int)+1,minlength=3).tolist()
    stat = {"frames":n, "negative_pending_positive":cnt,
            "mean_240_480_mrad_s":rates[:,1:].mean(axis=0).tolist()}
    if truth==0:
        num = cnt[0]+cnt[2]
        stat.update(false_frames=num, pass_5pct=num*100<=5*n, pass_target=num*1000<15*n)
    else:
        num, wrong = (cnt[2],cnt[0]) if truth>0 else (cnt[0],cnt[2])
        stat.update(correct_frames=num, wrong_frames=wrong, pass_target=num*100>88*n and wrong==0)
    stat["primary_percent"] = 100*num/n
    return stat


def verify_row(row, rep, cfg, common, previous, error):
    arm, truth, beta = row["arm"], row["truth"], row["beta_deg"]
    bits = {"static14":14, "static16":16}.get(arm,12)
    assert row["bits"]==bits and row["overrange_count"]==[0,0,0]
    phase = np.asarray(row["phase_rad"])
    assert phase.shape==(6800,) and np.isfinite(phase).all() and np.max(abs(phase))<=np.pi
    raw = common.body_angle(phase,cfg["B"])
    angle = common.corrected_angle(phase,raw,np.asarray(cfg["weights"]),1/1700)
    rates = common.window_rates(angle,1700)
    d = common.decision(rates,cfg["D"],np.asarray(cfg["Z"])[:,0])[:,1]
    assert np.flatnonzero(np.isfinite(rates[:,2]))[0]==815 and np.all(d[:815]==0)
    stats = {key:epoch_stats(truth,rates[i:],d[i:]) for key,i in EPOCHS.items()}
    counts = [e["negative_pending_positive"] for e in stats.values()]
    means = np.array([e["mean_240_480_mrad_s"] for e in stats.values()])
    check(counts,row["counts"]); check(means,row["means_mrad_s"],1e-10)
    error["matlab_rate_mean_mrad_s"] = max(error["matlab_rate_mean_mrad_s"],float(abs(means-row["means_mrad_s"]).max()))
    # 驱动误差均为全四秒统计。投影为载波幅值的双轴均方根，正交基幅值与正弦 RMS 相差 sqrt(2)。
    carrier = row["carrier_error_axis_RMS_uV"]
    wide = row["broadband_drive_RMS_uV"]
    iq = np.asarray(row["coherent_carrier_IQ_uV"])
    coherent = float(np.linalg.norm(iq)/np.sqrt(2))
    assert iq.shape==(2,2) and 0<carrier<=np.sqrt(2)*wide+1e-10 and coherent<=carrier+1e-10
    peak = row["peak_state_LSB"]
    if arm.startswith("ef"):
        assert 0<peak<=(1.0 if arm.endswith("dither") else .5)+1e-12
    else:
        assert peak==0
    if bits in (14,16) and rep<=3:
        archived = previous.pop((rep,beta,truth,bits))
        check(phase,archived["phase"],1e-13)
        check(counts,archived["counts_negative_pending_positive"])
        check(means,archived["mean_240_480_mrad_s"],1e-10)
        error["archive_phase_rad"] = max(error["archive_phase_rad"],float(abs(phase-archived["phase"]).max()))
        if rep==1:
            check(rates,archived["rates"],1e-9);check(d,archived["direction"])
            check(iq,archived["coherent"],1e-8)
            check([carrier,wide],[archived["carrier"],archived["broadband"]],1e-8)
            error["archive_carrier_uV"] = max(error["archive_carrier_uV"],float(abs(carrier-archived["carrier"])))
    return {"rep":rep,"beta_deg":beta,"truth":truth,"arm":arm,"bits":bits,"carrier_uV":carrier,
            "coherent_uV":coherent,"broadband_uV":wide,"peak_state_LSB":peak,"epochs":stats}


def rms(rows, field):
    # 每轨相同长度、时钟和驱动窗，先对能量求平均，最后开方。
    return math.sqrt(sum(r[field]**2 for r in rows)/len(rows))


def pool(rows, epoch):
    stats = [r["epochs"][epoch] for r in rows]
    count = np.sum([s["negative_pending_positive"] for s in stats],axis=0).tolist()
    primary = [s["primary_percent"] for s in stats]
    static = rows[0]["truth"]==0
    out = {"trajectories":len(rows),"negative_pending_positive":count,"primary_percent":sum(primary)/len(rows),
           "worst_percent":max(primary) if static else min(primary),
           "target_pass_count":sum(s["pass_target"] for s in stats),
           "mean_240_480_mrad_s":np.mean([s["mean_240_480_mrad_s"] for s in stats],axis=0).tolist()}
    if static:
        out["original_5pct_pass_count"] = sum(s["pass_5pct"] for s in stats)
    else:
        out["wrong_frames"] = sum(s["wrong_frames"] for s in stats)
    return out


def compare(rows, original, modified):
    """同一组初角、真值和种子一一配对，正数 dB 表示该误差变小。"""
    before = {(r["rep"],r["beta_deg"],r["truth"]):r for r in rows if r["arm"]==original}
    after = {(r["rep"],r["beta_deg"],r["truth"]):r for r in rows if r["arm"]==modified}
    assert before.keys()==after.keys()
    result = {"reference":original,"candidate":modified,"matched_trajectories":len(before)}
    for field in ("carrier_uV","broadband_uV"):
        ratio = [20*math.log10(before[k][field]/after[k][field]) for k in before]
        result[field+"_reduction_dB"] = {"pooled":20*math.log10(rms(before.values(),field)/rms(after.values(),field)),
                                          "min":min(ratio),"max":max(ratio)}
    for epoch in EPOCHS:
        result[epoch] = {}
        for label,truth in TRUTHS.items():
            # 静止要少报，弱速要多报对方向；另外单列反向帧变化。
            keys = [k for k in before if k[2]==truth]
            change = [after[k]["epochs"][epoch]["primary_percent"]-before[k]["epochs"][epoch]["primary_percent"] for k in keys]
            better = [x*(-1 if truth==0 else 1) for x in change]
            result[epoch][label] = {"candidate_minus_reference_pp":sum(change)/len(change),
                                    "improved_tied_worse":[sum(x>0 for x in better),sum(x==0 for x in better),sum(x<0 for x in better)]}
            if truth:
                result[epoch][label]["wrong_delta"] = sum(after[k]["epochs"][epoch]["wrong_frames"]-before[k]["epochs"][epoch]["wrong_frames"] for k in keys)
    return result


def group(rows, arms):
    out = {}
    for arm in arms:
        chosen = [r for r in rows if r["arm"]==arm]
        metrics = {field:rms(chosen,field) for field in ("carrier_uV","coherent_uV","broadband_uV")}
        metrics["peak_state_LSB"] = max(r["peak_state_LSB"] for r in chosen)
        for epoch in EPOCHS:
            metrics[epoch] = {k:pool([r for r in chosen if r["truth"]==v],epoch) for k,v in TRUTHS.items()}
            metrics[epoch]["all_target_pass"] = all(r["epochs"][epoch]["pass_target"] for r in chosen)
        out[arm] = metrics
    return {"arms":out,"paired":[compare(rows,a,b) for a,b in COMPARISONS]}


def main():
    folder = Path(__file__).resolve().parent
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--project",type=Path,default=folder.parents[1])
    opt = ap.parse_args()
    prior = opt.project/"research"/"dac_drive_trace_20261202"
    sys.path.insert(0,str(prior))
    import check_timing66 as common
    previous, trace, old_seeds = previous_records(prior,common)
    cal = read(opt.project/"research"/"matched_direction_windows_20261130"/"timing62_calibration.json")
    protocol = folder/"timing68_protocol.json"
    p = read(protocol)
    assert [p[k] for k in ("physical_clock_Hz","carrier_Hz","frames","drive_ticks","frame_ticks","adc_bits","split_Hz")]==[5440000,6800,6800,800,3200,16,.05]
    assert p["seed_rows"][:3]==old_seeds and len(p["seed_rows"])==4 and p["seed_rows"][-1] not in old_seeds
    assert p["archived_angles_deg"]==trace["angles_deg"] and p["extra_angles_deg"]==[26.71875,63.28125]
    assert set(p["truth_mrad_s"])==set(TRUTHS.values())
    assert set(p["arms"])=={"static14","static16","static12","ef12_exact","ef12_shift","static12_dither","ef12_shift_dither"}
    paths = [folder/f"timing68_rep{i}.json" for i in range(1,5)]
    assert set(folder.glob("timing68_rep*.json"))==set(paths),"需要全部四份种子回执"
    shift = 2-2**-14-2**-20
    zero = p["physical_clock_Hz"]*math.acos(shift/2)/(2*math.pi)
    rows = []
    err = {"matlab_rate_mean_mrad_s":0.,"archive_phase_rad":0.,"archive_carrier_uV":0.}
    for i,path in enumerate(paths,1):
        cfg = read(path)
        assert cfg["rep"]==i and cfg["seeds"]==p["seed_rows"][i-1]
        check(cfg["B"],trace["B"]);check(cfg["weights"],np.asarray(trace["split_calibration"])[:,1])
        check(cfg["D"],cal["D"]);check(cfg["Z"],cal["Z"])
        check(cfg["exact"],2*math.cos(2*math.pi/800),1e-15);check(cfg["shift"],shift);check(cfg["shift_zero_Hz"],zero,1e-8)
        angles = p["archived_angles_deg"] if i<=3 else p["extra_angles_deg"]
        expected = {(b,t,a) for b in angles for t in TRUTHS.values() for a in p["arms"]}
        keys = {(r["beta_deg"],r["truth"],r["arm"]) for r in cfg["rows"]}
        assert keys==expected and len(cfg["rows"])==len(expected)==42
        rows.extend(verify_row(r,i,cfg,common,previous,err) for r in cfg["rows"])
        print("Verified",path.name,len(rows),flush=True)
    assert len(rows)==168 and not previous
    groups = {"archived":group([r for r in rows if r["rep"]<=3],p["arms"]),
              "new":group([r for r in rows if r["rep"]==4],p["arms"]),"all":group(rows,p["arms"])}
    for name,summary in groups.items():
        for arm,m in summary["arms"].items():
            print(name,arm,round(m["carrier_uV"],6),round(m["broadband_uV"],4),
                  [[round(m[e][v]["primary_percent"],2) for v in TRUTHS] for e in EPOCHS])
    score = {"trajectories":len(rows),"digital_frames":len(rows)*6800,"archive_trajectories":36,
             "archive_full_drive_projection_checks":12,"max_differences":err,"shift_zero_Hz":zero,
             "sha256_lf":{f.name:hashlib.sha256(f.read_bytes().replace(b"\r\n",b"\n")).hexdigest() for f in [protocol,*paths]},
             "primary_percent":{"static":"false","positive":"correct","negative":"correct"},
             "carrier_definition":"RMS across axes and frames of the carrier projection vector magnitude, in microvolts. Not SFDR.",
             "groups":groups,"rows":rows}
    target = folder/"timing68_score.json"
    temp = target.with_suffix(".json.tmp")
    temp.write_text(json.dumps(score,allow_nan=False,indent=1)+"\n",encoding="utf-8",newline="\n")
    temp.replace(target)


if __name__=="__main__":
    main()
