"""直接读取第79/80号归档波形。复用项目估计器，分别按原24故障和新增3工况计数。"""
from collections import Counter, defaultdict
from pathlib import Path
import json, sys, hashlib, zipfile
import xml.etree.ElementTree as ET
import numpy as np

# 脚本归入 research/ 的独立目录后自动使用本地副本。
ROOT = next((p for p in Path(__file__).resolve().parents
             if (p / "research" / "guard_joint_rtl_20261210" / "guard80.py").is_file()),
            Path(r"G:\学习资料\HRG\HRG_WA"))
E = ROOT / "research" / "guard_joint_rtl_20261210"
sys.path.insert(0, str(E))
import check_timing80 as m


def read(path):
    return json.loads(path.read_bytes())


def replay():
    # 每条轨迹只和本算法同噪声的完整参考比较，避免混用旧算法的静止基数。
    cfg = read(m.P79_DIR / "timing79_protocol.json")
    replay_cases = read(m.P79_DIR / "timing79_cases.json")
    edges = (np.array(cfg["motion_s"]) * m.HZ).astype(int)
    counts = defaultdict(Counter)
    traces = []
    hashes = {}
    for sid, sensor in enumerate(replay_cases["sensors"], 1):
        name = sensor["dataset"]
        if not name.startswith("timing79"):
            continue
        meta = read(m.P79_DIR / (name + ".json"))
        n = int(meta["frames"])
        blob = (m.P79_DIR / (name + ".bin")).read_bytes()
        hashes[name] = hashlib.sha256(blob).hexdigest()
        data = np.frombuffer(blob, dtype="<f8").reshape(12, 3, n)
        post = np.arange(n) >= 3400
        ix = np.array(sensor["index"], dtype=int)
        clean, decisions = {}, {}
        for cid, case in enumerate(replay_cases["cases"], 1):
            if case["sensor"] != sid:
                continue
            kind = case["kind"]
            v = np.array(sensor["phase"])
            if kind == "absent":
                v[:] = np.nan
            if kind.startswith("gap"):
                v[(ix >= 3*m.HZ) & (ix < 5*m.HZ)] = np.nan
            if case["amp"]:
                j = int(np.searchsorted(ix, case["event"]))
                v[j:None if kind == "step" else j+1] += case["amp"]/1000
            fr = m.ref.from_reference(n, ix, v) if kind != "absent" else np.full(n,np.nan)
            subset = "24" if kind in ("step", "spike") else kind
            for r, (info, (az, s3, ph)) in enumerate(zip(meta["rows"], data)):
                pol = int(info["polarity"])
                labels = np.sign(cfg["motion_mrad_s"]).astype(int)*pol
                actual = np.repeat(labels, np.diff(edges))
                move = actual != 0
                raw = m.common.body_angle(az, meta["B"])
                dw, za = m.extract_thresh(meta)
                d, ready, alarm, short, long, _ = m.run_g79_on_row(
                    az, s3, ph, raw, fr, "immediate", meta["B"], dw, za)
                out = m.g80.estimate80(az, s3, ph, np.where(np.isfinite(fr), fr, 50.),
                      np.isfinite(fr), raw, m.C, g_rec=680, z_thr=dw, d_thr=za)
                for method, direction, ok, iso, s, l in [
                    ("79i",d,ready,alarm,short,long),
                    ("80v2",out["direction"],out["ready"],out["ref_isolated"],out["rate80"],out["rate480"])]:
                    # 纯静止与运动轨迹的回零分开。分母包括停发帧和未定向帧。
                    wrong = ((pol == 0) & (direction != 0)) | (move & (direction == -actual))
                    correct = move & (direction == actual)
                    if kind == "clean":
                        clean[method, r] = wrong, correct
                    old_wrong, old_correct = clean[method, r]
                    extra = post & wrong & ~old_wrong
                    segs = m.score_segs_80(direction,s,l,ok,pol,edges,labels)
                    assert int(correct.sum()+(move & ~ok).sum()+(move & ok & (direction == 0)).sum()
                               +(move & (direction == -actual)).sum()) == int(move.sum())
                    tally = Counter(total=1, extra=int(extra.sum()), lost=int((old_correct & ~correct).sum()),
                                    blocked=int((post & ~ok).sum()), motion=int(move.sum()),
                                    motion_bad=int((move & (direction == -actual)).sum()), motion_ok=int(correct.sum()),
                                    motion_blocked=int((move & ~ok).sum()), motion_pending=int((move & ok & (direction == 0)).sum()),
                                    static_bad=int(((pol == 0) & post & (direction != 0)).sum()),
                                    static_total=int(((pol == 0) & post).sum()), passed=int(all(z["passed"] for z in segs)),
                                    harmed=int(extra.any()))
                    if subset == "24" and extra.any():
                        first = int(np.flatnonzero(extra)[0])
                        alarm_at = np.flatnonzero(iso & (np.arange(n) >= case["event"]))
                        first_alarm = int(alarm_at[0]) if len(alarm_at) else -1
                        if first_alarm < 0:
                            tally["never_isolated"] += 1
                        elif first_alarm > first:
                            tally["late_isolation"] += 1
                        else:
                            tally["err_at_or_after_isolation"] += 1
                        if method == "80v2":
                            traces.append(dict(case=cid, row=r+1, dataset=name, angle=info["angle"],
                                               event=case["event"], kind=kind, mrad=case["amp"],
                                               extra=int(extra.sum()), first_extra=first, first_isolation=first_alarm))
                    counts[method+"_"+subset].update(tally)
                    if kind != "clean":
                        counts[method+"_27"].update(tally)
                    if subset == "24":
                        counts[method+"_a"+str(info["angle"])].update(tally)
                    decisions[method] = tally
                if subset == "24":
                    key = "more" if decisions["80v2"]["extra"] > decisions["79i"]["extra"] else (
                          "less" if decisions["80v2"]["extra"] < decisions["79i"]["extra"] else "equal")
                    counts["paired_extra"][key] += 1
                    if decisions["80v2"]["extra"] and not decisions["79i"]["extra"]:
                        counts["paired_extra"]["new_failure"] += 1
    ref = read(E / "timing80_score.json")["tier2_holdout79"]["methods"]
    for prefix, tag in [("79i","g79_immediate"), ("80v2","g80_v2_rec680")]:
        for key in ["extra","lost","blocked","passed","total"]:
            assert counts[prefix+"_27"][key] == ref[tag][key], (prefix,key,counts[prefix+"_27"][key],ref[tag][key])
    return dict(counts=counts, traces=traces, sha256=hashes)


def inspect_slx():
    # 解包只查模型保存时的 XML 拓扑。标量编译须另查 Simulink 编译审计。
    model = E / "hrg_wa80_native.slx"
    with zipfile.ZipFile(model) as z:
        assert z.testzip() is None
        roots = {k: ET.fromstring(z.read(k)) for k in z.namelist() if k.startswith("simulink/systems/") and k.endswith(".xml")}
    counts = Counter(b.attrib["BlockType"] for v in roots.values() for b in v.iter("Block"))
    top = roots["simulink/systems/system_root.xml"]
    groups = defaultdict(list)
    for block in top.iter("Block"):
        groups[block.get("BlockType")].append(block.get("Name"))
    fx = read(E/"timing80_parity_fixtures.json")["fixtures"]
    return dict(sha256=hashlib.sha256(model.read_bytes()).hexdigest(), xml_systems=len(roots), total=sum(counts.values()),
                counts=counts, root=groups, fixture_counts=Counter(f'{x["source"]}_pol{x["polarity"]}' for x in fx))


def timing_probe():
    # 仅考察固定延时一帧。内存中复制估计函数并改变参考更新相位，不接触物理量真值和历史文件。
    from types import FunctionType
    f = m.g80.estimate80
    shifted = FunctionType(f.__code__,dict(f.__globals__,REF_FIRST_EDGE=638),f.__name__,f.__defaults__)
    doc = read(m.P79_DIR / "timing79_cases.json")
    results, examples = defaultdict(Counter), []
    for sid, sensor in enumerate(doc["sensors"], 1):
        name = sensor["dataset"]
        if not name.startswith("timing79"):
            continue
        meta = read(m.P79_DIR / (name + ".json"))
        n = int(meta["frames"])
        data = np.fromfile(m.P79_DIR / (name+".bin"),dtype="<f8").reshape(12,3,n)
        ix = np.array(sensor["index"],dtype=int)
        clean = {}
        for cid, ev in enumerate(doc["cases"],1):
            if ev["sensor"]!=sid or ev["kind"] not in ("clean","step","spike"):
                continue
            v = np.array(sensor["phase"])
            if ev["amp"]:
                j = int(np.searchsorted(ix,ev["event"]))
                v[j:None if ev["kind"]=="step" else j+1] += ev["amp"]/1000
            fr = m.ref.from_reference(n,ix,v)
            late = np.r_[50.,fr[:-1]]
            for r in [0,3,6,9]:
                az,s3,ph = data[r]
                raw = m.common.body_angle(az,meta["B"])
                for scenario,estimator,ref_data in [("normal",f,fr),("late",f,late),("phase_shift",shifted,late)]:
                    x = estimator(az,s3,ph,ref_data,np.isfinite(ref_data),raw,m.C)
                    d,iso = x["direction"],x["ref_isolated"]
                    if ev["kind"]=="clean":
                        clean[scenario,r] = d
                        continue
                    extra = np.flatnonzero((np.arange(n)>=3400) & (d!=0) & (clean[scenario,r]==0))
                    alarms = np.flatnonzero(iso)
                    agg = results[scenario]
                    agg.update(n=1,extra=len(extra),affected=int(len(extra)>0),
                               blocked=int((~x["ready"][3400:]).sum()),total_bad=int((d[3400:]!=0).sum()))
                    if cid==53 and r in (0,6):
                        examples.append(dict(case=cid,row=r+1,scenario=scenario,extra=len(extra),
                                             first_extra=int(extra[0]) if len(extra) else None,
                                             first_iso=int(alarms[0]) if len(alarms) else None,iso_frames=len(alarms)))
    return dict(static_fault_totals=results,examples=examples)


if __name__ == "__main__":
    out = dict(slx=inspect_slx(), **replay(), timing=timing_probe())
    tier3, _ = m.eval_tier3_new80()
    tier3.pop("sensors")
    assert tier3 == read(E / "timing80_score.json")["tier3_new80_physical"]
    out["tier3_rechecked"] = True
    Path(__file__).with_suffix(".json").write_text(json.dumps(out,ensure_ascii=False,indent=2)+"\n",encoding="utf-8",newline="\n")
