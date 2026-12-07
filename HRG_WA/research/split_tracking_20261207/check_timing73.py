"""第73号配对复算。所有方法共用同一相位，真值只用于生成独立传感器、上限对照和事后评分。"""
import argparse
import hashlib
import itertools
import json
from pathlib import Path
import sys
import numpy as np
from split73 import HZ,N,basis,calibrate,phase_sensor,from_reference,from_iq,guard,correct,test_guard

HERE=Path(__file__).resolve().parent
EDGES=(0,4250,8500,12750,17000,20400)


def read(name):
    return json.loads(name.read_text(encoding="utf-8-sig"))


def save(name,value):
    (HERE/name).write_text(json.dumps(value,allow_nan=False,separators=(",",":"))+"\n",encoding="utf-8",newline="\n")


def load(block,p,hashes):
    prefix=HERE/f"timing73_b{block}"
    cfg=read(prefix.with_suffix(".json"))
    assert cfg["block"]==block
    if block:
        panel=[1,1,1,2,3,3][block-1]
        si=[1,2,3,1,1,2][block-1]
        c=p["panels"][panel-1]
        assert cfg["seed"]==c["seeds"][si-1] and cfg["panel"]==panel and cfg["seed_index"]==si
        levels=p["split_after_mHz"]; pols=p["polarities"]; n=N
    else:
        c=p["calibration"];levels=c["split_mHz"];pols=[0];n=c["frames"]
        assert cfg["seed"]==c["seed"] and cfg["panel"]==0
    grid=list(itertools.product(c["angles_deg"],levels,pols))
    assert [(r["angle"],r["split"],r["polarity"]) for r in cfg["rows"]]==grid
    assert cfg["frames"]==n
    for r in cfg["rows"]:
        assert r["valid"]==n and not any(r["clips"]),r
    path=prefix.with_suffix(".bin")
    hashes[path.name]=hashlib.sha256(path.read_bytes()).hexdigest()
    data=np.fromfile(path,dtype="<f8").reshape(len(grid),2,n)
    assert np.isfinite(data).all() and abs(data[:,0]).max()<=np.pi and abs(data[:,1]).max()<=1
    return cfg,data


def tails(d,rate,ready,sign):
    # 失效也计入总数。零速时无效导致的待确认不能算成静止通过。
    targets=(0,sign,0,-sign,0)
    results=[]
    for i,(a,b) in enumerate(zip(EDGES,EDGES[1:])):
        y=targets[i]; idx=slice(b-HZ,b);v=d[idx]
        hit=int((v==y).sum());bad=int((v==-y if y else v!=0).sum())
        blocked=int((~ready[idx]).sum())
        ok=bool(not blocked and (hit*100>88*HZ and not bad if y else bad*1000<15*HZ))
        # 将连续待确认与拒发分列。零速段本来就以零为目标，不将它解释为运动待确认。
        run=np.diff(np.r_[0,((v==0)&ready[idx]).astype(int),0])
        longest=int((np.flatnonzero(run==-1)-np.flatnonzero(run==1)).max(initial=0)) if y else None
        entry=dict(target=y,correct=hit,bad=bad,blocked=blocked,passed=ok,longest_pending=longest,
                   mean480=float(rate[idx,2].mean()),mean80=float(rate[idx,0].mean()))
        if sign and i:
            # 继承第72号首次连续200帧规则。切换前与本段任意缺测均禁止认领恢复。
            prior=bool(np.sum(d[a-200:a]==targets[i-1])>=180 and d[a-1]!=y)
            z=d[a:b];u=np.r_[0,np.cumsum(z==y)]
            ix=np.flatnonzero(u[200:]-u[:-200]==200)
            good=bool(prior and ready[a-200:b].all() and len(ix) and not
                       np.any(z[ix[0]:]==-y if y else z[ix[0]:]!=0))
            entry.update(recovery=good,confirm_s=(int(ix[0])+200)/HZ if good else None)
        results.append(entry)
    return results


def compare72(memory,cfg,r,az,d):
    # 同物理矩阵、补偿和种子时，新增S3观测不应改变前一版的轨迹或判决。
    if cfg["panel"]==3 or r["polarity"]!=1 or r["split"]==45:
        return 0
    suff="m7_fix_heat" if r["split"]==55 else "m7_fix"
    prefix=memory/("timing72_p%d_"%cfg["panel"]+suff)
    old=read(prefix.with_suffix(".json"))
    j,= [j for j,z in enumerate(old["rows"]) if z["beta"]==r["angle"] and z["seed"]==cfg["seed"]]
    ref=np.memmap(prefix.with_suffix(".bin"),dtype="<f8",mode="r").reshape(-1,N)[j]
    np.testing.assert_array_equal(az,ref)
    np.testing.assert_array_equal(d,np.frombuffer(old["rows"][j]["direction"].encode(),dtype=np.uint8).astype(int)-49)
    return 1


def report(records,p):
    # 同一初角和种子下，正负镜像的半差度量真实运动，半和度量共同偏置。
    result=[]
    for panel in (1,2,3):
        for split,method in itertools.product(p["split_after_mHz"],p["methods"]):
            group=[r for r in records if (r["panel"],r["split"],r["method"])==(panel,split,method)]
            if not group:
                continue
            parts={pol:[r for r in group if r["polarity"]==pol] for pol in (0,1,-1)}
            m=len(parts[0]); assert m*3==len(group)
            moving=parts[1]+parts[-1]
            def score(pool,k):
                seg=[r["segments"][k] for r in pool]
                return dict(total=len(seg),passed=sum(z["passed"] for z in seg),
                            blocked=sum(z["blocked"] for z in seg),bad=sum(z["bad"] for z in seg),
                            worst_correct_pct=min(z["correct"] for z in seg)/17,
                            recoveries=sum(z.get("recovery",False) for z in seg))
            pair=[]
            for a,b in zip(parts[1],parts[-1]):
                assert (a["angle"],a["block"])==(b["angle"],b["block"])
                for k in (1,3):
                    x,y=a["segments"][k],b["segments"][k]
                    gain=(x["mean480"]-y["mean480"])/(.02*x["target"])
                    even=(x["mean480"]+y["mean480"])/2
                    valid=not (x["blocked"] or y["blocked"])
                    pair.append(dict(segment=k,block=a["block"],angle=a["angle"],gain=gain,even=even,
                                     valid=valid,passed=valid and .9<=gain<=1.1))
            out=dict(panel=panel,split=split,method=method,n=m,static=score(parts[0],4),
                     returns=[score(moving,k) for k in (2,4)],motion=[score(moving,k) for k in (1,3)],
                     gain_pass=[sum(z["passed"] for z in pair if z["segment"]==k) for k in (1,3)],
                     pairs=pair,all_tail_pass=sum(all(x["passed"] for x in r["segments"]) for r in group),
                     post_mae_mHz=max((r["last_mae_mHz"] for r in group if r["last_mae_mHz"] is not None),default=None),
                     availability_pct=100*np.mean([r["available"] for r in group]))
            result.append(out)
            if panel!=2:
                print(panel,split,method,'S',out["static"]["passed"],'R',[z["recoveries"] for z in out["returns"]],
                      'M',[z["passed"] for z in out["motion"]], 'G',out["gain_pass"],'all',out["all_tail_pass"],
                      'av',round(out["availability_pct"],1))
    return result


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--common",type=Path,default=HERE.parent/"dac_drive_trace_20261202")
    parser.add_argument("--memory",type=Path,default=HERE.parent/"dac_memory_20261207")
    parser.add_argument("--partial",action="store_true")
    args=parser.parse_args()
    sys.path.insert(0,str(args.common))
    import check_timing66 as common
    p=read(HERE/"timing73_protocol.json");hashes={}
    assert p["frames"]==N and p["frame_Hz"]==HZ and p["split_step_s"]*HZ==EDGES[2]
    assert p["methods"]==["legacy50","new50","reference","iq","oracle"]
    angles=p["calibration"]["angles_deg"]+sum([x["angles_deg"] for x in p["panels"]],[])
    assert len(angles)==len(set(angles))
    seeds=[p["calibration"]["seed"]]+sum([x["seeds"] for x in p["panels"]],[])
    assert len(set(sum(seeds,[])))==21
    faults=test_guard()
    cfg0,data=load(0,p,hashes)
    cal=calibrate(data,cfg0["rows"],cfg0["B"],p["calibration"])
    print("Calibration",cal["stats"],"minimum",cal["min_sensitivity"])
    old=read(args.memory/"timing72_p1_m7_fix.json")
    matched=0;records=[];sensors=[]
    for b in range(1,7):
        if args.partial and not (HERE/f"timing73_b{b}.json").exists():
            continue
        cfg,signals=load(b,p,hashes)
        assert all(cfg[k]==cfg0[k]==old[k] for k in ("D","Z","B","weights"))
        ref={}
        for split in p["split_after_mHz"]:
            physical=np.full(N,50.);physical[8500:]=split
            idx,phase=phase_sensor(physical,cfg["panel"],cfg["seed_index"])
            ref[split]=(physical,from_reference(N,idx,phase))
            sensors.append(dict(block=b,split=split,phase=phase.tolist()))
        for r,(az,s3) in zip(cfg["rows"],signals):
            raw=common.body_angle(az,cfg["B"])
            X=basis(az)
            truth,ext=ref[r["split"]]
            est=from_iq(X,s3,cal)
            for method in p["methods"]:
                m={"reference":ext,"iq":est,"oracle":truth}.get(method,np.full(N,50.))
                held,ready=guard(m)
                if method=="legacy50":
                    a=common.corrected_angle(az,raw,np.array(cfg["weights"]),1/HZ)
                else:
                    a=correct(X,raw,held,cal)
                rates=common.window_rates(a,HZ)
                d=common.decision(rates,cfg["D"],np.array(cfg["Z"])[:,0])[:,1]
                d[~ready]=0
                if method=="legacy50":
                    matched+=compare72(args.memory,cfg,r,az,d)
                use=ready[-HZ:]
                err=abs(held[-HZ:]-truth[-HZ:])
                rec=dict(block=b,panel=cfg["panel"],angle=r["angle"],polarity=r["polarity"],
                         split=r["split"],method=method,available=float(np.mean(ready[8500:])),
                         last_mae_mHz=float(err[use].mean()) if use.any() else None,
                         decision_sha256=hashlib.sha256((d+1+4*ready).astype("u1").tobytes()).hexdigest(),
                         segments=tails(d,rates,ready,r["polarity"]))
                records.append(rec)
    summary=report(records,p)
    print("Prior matches",matched)
    if args.partial:
        return
    assert len(records)==810 and len(summary)==45 and matched==28
    save("timing73_fit.json",cal)
    save("timing73_reference.json",sensors)
    save("timing73_score.json",dict(matches=matched,faults=faults,sha256=hashes,summary=summary,records=records))


if __name__=="__main__":
    main()
