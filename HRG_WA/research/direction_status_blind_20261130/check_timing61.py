"""分别核验专用静止标定、盲态输出位与解盲评分。候选无效、方向待定、错误确认分别计数。"""
import argparse
from collections import defaultdict
import importlib.util
import json
from pathlib import Path

import numpy as np


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def load_fit(prior):
    spec=importlib.util.spec_from_file_location("causal_window_reference",prior/"check_timing59.py")
    module=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.fit


def validate_calibration(folder,fit):
    s=read(folder/"timing61_protocol.json");q=s["calibration"];c=read(folder/"timing61_calibration.json")
    clock=np.array(c["time_s"]);dt=1/s["frame_rate_Hz"];data=[];from_angles=[];seen=set();seeds=set()
    assert c["revision"]==s["revision"] and np.allclose(np.diff(clock),dt,rtol=0,atol=1e-12)
    for row in c["rows"]:
        angle=np.array(row["angle_rad"]);valid=np.array(row["valid"],bool)
        sample=fit(clock,angle,valid,dt,[136,408]);rates=np.array(row["rates_mrad_s"],float)
        assert np.array_equal(np.isfinite(sample),np.isfinite(rates)) and np.nanmax(np.abs(sample-rates))<1e-7
        a=q["angles_deg"].index(row["beta_deg"]);k=a*q["repetitions"]+row["rep"]
        assert np.array_equal(row["seeds"],np.array(q["seeds_base"])+k*np.array(q["seed_stride"]))
        seen.add((row["beta_deg"],tuple(row["offset_16"]),row["rep"]));seeds.add(tuple(row["seeds"]))
        r=rates[q["skip_frames"]:]
        assert len(clock)==q["frames"] and np.all(np.isfinite(r))
        data.append(np.column_stack((np.abs(r[:,0]-r[:,1]),np.abs(r[:,1]))))
        ref=sample[q["skip_frames"]:]
        from_angles.append(np.column_stack((np.abs(ref[:,0]-ref[:,1]),np.abs(ref[:,1]))))
    assert len(seen)==len(c["rows"])==12 and len(seeds)==6
    stored=np.array(c["limits_mrad_s"]);pooled=np.concatenate(data);rank=int(np.ceil(len(pooled)*q["quantile"]))
    limits=np.sort(pooled,axis=0)[rank-1]
    assert c["retained_frames"]==len(pooled)==19008 and c["rank"]==rank
    assert np.allclose(stored,limits,rtol=0,atol=1e-13)
    assert np.allclose(stored,np.sort(np.concatenate(from_angles),axis=0)[rank-1],rtol=0,atol=1e-10)
    return s,c,stored,seeds


def release(pair,lim):
    """直接从双窗估计得到四组数值、有效位和方向声明；待确认绝不计为方向正确。"""
    a,b=pair.T
    short,long=np.isfinite(a),np.isfinite(b)
    both=short&long
    legacy=both&((np.sign(a)==np.sign(b))|((np.abs(a)<=.05)&(np.abs(b)<=.05)))
    known=both&(np.abs(b)>lim[1])&(np.abs(a-b)<=lim[0])
    num=np.column_stack((long,legacy,known,long))
    confirmed=np.column_stack((long&(b!=0),legacy&(b!=0),known,known))
    val=np.where(num,b[:,None],np.nan);direction=np.where(confirmed,np.sign(b)[:,None],0)
    return val,direction,num,confirmed


def truth_series(s,k):
    """独立用时域状态更新重建外加转速；标定、双窗估计与发布器不调用此函数。"""
    q=s["holdout"];idx=(k-1)%11;family=q["families"][idx//2]
    polarity=0 if family=="zero" else (1 if idx%2==0 else -1)
    edges=(np.array(q["event_base0"])+np.mod(k*np.array(q["event_stride"]),q["event_modulus"])).astype(int)
    amp=q["amplitudes_urad_s"][idx//2];v=np.zeros(q["frames"],int)
    for i,target in enumerate((polarity*amp,-polarity*amp,0)):
        e=edges[i];end=edges[i+1] if i<2 else len(v);old=v[e-1]
        for n in range(e,end):
            if family!="ramp300":
                old=target
            elif (n-e)%q["ramp_hold_frames"]==0:
                old+=int(np.clip(target-old,-q["ramp_increment_urad_s"],q["ramp_increment_urad_s"]))
            v[n]=old
    return family,polarity,edges,v


def measures(v,d,mask,truth,limit):
    ref=truth[mask];val=v[mask];direc=d[mask];available=np.isfinite(val);known=direc!=0;nz=ref!=0
    correct=known&nz&(direc==np.sign(ref));wrong=known&nz&(direc!=np.sign(ref))
    return {"opportunities":len(ref),"numeric":int(available.sum()),"confirmed":int(known.sum()),
            "numeric_pending":int((available&~known).sum()),"no_numeric":int((~available).sum()),
            "numeric_wrong_sign":int((available&nz&(np.sign(val)!=np.sign(ref))).sum()),
            "correct_confirmed":int(correct.sum()),"wrong_confirmed":int(wrong.sum()),
            "false_direction_at_zero":int((known&~nz).sum()),
            "numeric_out_of_tolerance":int((available&(np.abs(val-ref)>limit)).sum()),
            "squared_error":float(np.sum((val[available]-ref[available])**2))}


def dwell_ms(t,val,direc,truth,first,stop,dt,limit,n):
    region=slice(first,stop);v=val[region];d=direc[region];ref=truth[region]
    good=np.isfinite(v)&(d!=0)&(d==np.sign(ref))&(np.abs(v-ref)<=limit)
    win=np.lib.stride_tricks.sliding_window_view(good,n).all(axis=1)
    hits=np.flatnonzero(win)
    return round(float(1000*(t[first+hits[0]+n-1]-first*dt)),6) if len(hits) else None


def summarize(rows):
    result={key:sum(row[key] for row in rows) for key in rows[0] if key!="dwell_ms"}
    all_frames=result["opportunities"];available=result["numeric"];sse=result.pop("squared_error")
    result.update(trajectories=len(rows),numeric_coverage=available/all_frames,
                  correct_confirmed_coverage=result["correct_confirmed"]/all_frames,
                  false_direction_fraction=result["false_direction_at_zero"]/all_frames,
                  conditional_error_rms_mrad_s=(sse/available)**.5 if available else None)
    for metric in ("correct_confirmed","false_direction_at_zero"):
        per_trace=[r[metric]/r["opportunities"] for r in rows]
        result["per_trace_"+metric+"_range"]=[min(per_trace),max(per_trace)]
    if "dwell_ms" in rows[0]:
        hits=[r["dwell_ms"] for r in rows if r["dwell_ms"] is not None]
        result["dwell"]={"confirmed_trajectories":len(hits),"median_ms":float(np.median(hits)) if hits else None,
                         "min_ms":min(hits,default=None),"max_ms":max(hits,default=None)}
    return result


def full(folder,fit,s,c,limits,cal_seeds):
    blind=read(folder/"timing61_blind.json");q=s["holdout"];z=s["scoring"];clock=np.array(blind["t"]);dt=1/s["frame_rate_Hz"]
    assert blind["revision"]==s["revision"] and np.allclose(limits,blind["limits"],rtol=0,atol=1e-13)
    frame=np.arange(len(clock));assert len(clock)==q["frames"] and np.allclose(clock,frame*dt+clock[0],atol=1e-12,rtol=0)
    estimates={};fit_error=0.;warm=[]
    weights=np.array([1,2,4,8])
    for row in blind["rows"]:
        assert set(row)=={"id","angles_rad","candidate_valid","rate_pair","numeric_bits","direction_bits","clip_ticks"}
        valid=np.array(row["candidate_valid"],bool);pair=np.array(row["rate_pair"],float)
        assert valid.all() and row["clip_ticks"]==[0,0]
        ref=fit(clock,np.asarray(row["angles_rad"]),valid,dt,[136,408])
        assert np.array_equal(np.isfinite(pair),np.isfinite(ref))
        fit_error=max(fit_error,float(np.nanmax(np.abs(pair-ref))))
        v,d,num,known=release(pair,limits)
        assert np.array_equal(num@weights,row["numeric_bits"]) and np.array_equal(known@weights,row["direction_bits"])
        assert np.array_equal(v[:,0],v[:,3],equal_nan=True) and np.array_equal(d[:,2],d[:,3])
        assert row["id"] not in estimates;estimates[row["id"]]=(pair,v,d,num,known)
        warm.append(int(np.flatnonzero(num[:,3])[0]))
    assert fit_error<1e-7 and set(warm)=={407} and set(estimates)==set(range(1,89))
    # 先验完匿名输出，才读取工况标签和原生回执。
    key=read(folder/"timing61_key.json");native=read(folder/"timing61_native.json")
    assert key["revision"]==native["revision"]==s["revision"] and native["fixture_cases"]==12
    policies=s["comparators"];groups=defaultdict(lambda:defaultdict(list));details=[];design=set();ids=set()
    parity=[];hold_seeds=set()
    for label in key["rows"]:
        k=label["seq"];id_=label["id"];a=label["beta_deg"];off=tuple(label["offset_16"])
        fam,sign,edges,integer=truth_series(s,k);truth=integer*.001
        assert (fam,sign,(k-1)//11+1)==(label["family"],label["polarity"],label["rep"]) and np.array_equal(label["edges0"],edges)
        seeds=tuple(label["seeds"]);assert np.array_equal(seeds,np.array(q["seeds_base"])+k*np.array(q["seed_stride"])) and seeds not in cal_seeds
        hold_seeds.add(seeds);design.add((k,a,off));ids.add(id_)
        pair,v,d,num,known=estimates[id_];masks={};first=None
        if fam=="zero":
            masks["zero_steady"]=frame>=z["zero_skip_frames"]
        else:
            first=int(np.flatnonzero((frame>=edges[1])&(truth*sign<0))[0])
            masks[fam+"_reverse"]=(frame>=first)&(frame<first+z["transition_frames"])
            steady=np.zeros(len(frame),bool)
            for i,p in enumerate((sign,-sign)):
                peak=max(abs(integer));reached=int(np.flatnonzero((frame>=edges[i])&(frame<edges[i+1])&(integer==p*peak))[0])
                steady|=(frame>=reached+z["settle_frames"])&(frame<edges[i+1])
            assert steady.any();masks[fam+"_steady"]=steady
        case={}
        for group,mask in masks.items():
            case[group]={}
            for j,p in enumerate(policies):
                m=measures(v[:,j],d[:,j],mask,truth,z["abs_error_mrad_s"])
                if p=="calibrated_tag":
                    short_ok=np.isfinite(pair[:,0]);long_ok=np.isfinite(pair[:,1])
                    both=mask&short_ok&long_ok
                    m["pending_long_in_zero_band"]=int((both&(np.abs(pair[:,1])<=limits[1])).sum())
                    m["pending_difference_only"]=int((both&(np.abs(pair[:,1])>limits[1])&(np.abs(pair[:,0]-pair[:,1])>limits[0])).sum())
                    m["pending_missing_short"]=int((mask&long_ok&~short_ok).sum())
                    assert m["numeric_pending"]==m["pending_long_in_zero_band"]+m["pending_difference_only"]+m["pending_missing_short"]
                if group.endswith("_reverse"):m["dwell_ms"]=dwell_ms(clock,v[:,j],d[:,j],truth,first,edges[2],dt,z["abs_error_mrad_s"],z["dwell_frames"])
                groups[group][p].append(m);case[group][p]=m
        details.append({"id":id_,"family":fam,"metrics":case})
        for n in native["runs"]:
            if (k,a,off)!=(n["seq"],n["beta_deg"],tuple(n["offset_16"])):continue
            assert np.max(np.abs(np.array(n["t"])-clock))<1e-12
            assert np.array_equal(n["physical_urad_s"],integer) and n["clip_ticks"]==[0,0]
            npair=np.asarray(n["rate_pair"],float);nv,nd,nn,nk=release(npair,limits)
            assert np.array_equal(nn@weights,n["numeric_bits"]) and np.array_equal(nk@weights,n["direction_bits"])
            assert np.array_equal(nd[:,3],n["tag_direction"]) and np.array_equal(nv[:,3],np.array(n["tag_value"],float),equal_nan=True)
            disagreement=(nd[:,3]!=d[:,3]);indices=np.flatnonzero(disagreement)
            boundary=[{"frame0":int(i),"time_s":float(clock[i]),"truth_mrad_s":float(truth[i]),
                       "fast_pair":pair[i].tolist(),"native_pair":npair[i].tolist(),
                       "fast_direction":int(d[i,3]),"native_direction":int(nd[i,3]),
                       "fast_margin_Z":float(abs(pair[i,1])-limits[1]),"native_margin_Z":float(abs(npair[i,1])-limits[1]),
                       "fast_margin_D":float(limits[0]-abs(pair[i,0]-pair[i,1])),
                       "native_margin_D":float(limits[0]-abs(npair[i,0]-npair[i,1]))} for i in indices]
            parity.append({"id":id_,"family":fam,"frames":len(clock),"own_input_exact":True,
                    "rate_pair_max_delta_mrad_s":np.nanmax(np.abs(npair-pair),axis=0).tolist(),
                    "tag_numeric_valid_mismatch":int((nn[:,3]!=num[:,3]).sum()),
                    "tag_direction_mismatch":len(indices),"boundary_frames":boundary,
                    "reverse_direction_mismatch":int(disagreement[masks[fam+"_reverse"]].sum())})
    expected={(k,a,tuple(o)) for k in range(1,23) for a in q["angles_deg"] for o in s["offset_16"]}
    assert ids==set(estimates) and design==expected and len(hold_seeds)==22 and len(parity)==2
    pool={n:{p:summarize(rr) for p,rr in pg.items()} for n,pg in groups.items()}
    screens={}
    for p in policies:
        tests={f:pool[f+"_reverse"][p]["wrong_confirmed"]<pool[f+"_reverse"]["fixed_long"]["wrong_confirmed"] for f in ("step300","ramp300")}
        tests["static_numeric_coverage"]=pool["zero_steady"][p]["numeric_coverage"]>=z["min_coverage"]
        tests["false_direction_at_zero"]=pool["zero_steady"][p]["false_direction_fraction"]<=z["max_stationary_false_direction"]
        tests.update({f:pool[f+"_steady"][p]["correct_confirmed_coverage"]>=z["min_coverage"] for f in ("step10","step30","step60")})
        screens[p]={"checks":tests,"pass":all(tests.values())}
    # 复用上轮三个已知边界帧，只作回放诊断，独立列出两条仿真链的确认状态。
    old=read(folder/"timing61_replay60.json")
    for item in old["rows"]:
        pair=np.array([item["fast_pair"],item["native_pair"]]);rv,rd,rn,rk=release(pair,limits)
        assert np.array_equal(rd[:,3],item["tag_directions"]) and np.array_equal(rn[:,3],item["tag_numeric_valid"])
    board={"revision":s["revision"],"protocol_commit":"bc93ae8","calibration_commit":"1da4520",
           "calibration_limits_D_Z_mrad_s":limits.tolist(),"calibration_frames":c["retained_frames"],
           "holdout_trajectories":len(design),"holdout_frames":len(design)*len(clock),"first_numeric_frame0":407,
           "max_independent_fit_delta_mrad_s":fit_error,"groups":pool,"screen":screens,"native_parity":parity,
           "fixed_gate_fixture_cases":native["fixture_cases"],"replay60":old["rows"],"per_case":details}
    (folder/"timing61_scoreboard.json").write_text(json.dumps(board,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
    for group in ("zero_steady","step10_steady","step30_steady","step60_steady","step300_reverse","ramp300_reverse"):
        print(group,[(p,round(m["numeric_coverage"],4),m["wrong_confirmed"],round(m["correct_confirmed_coverage"],4),round(m["false_direction_fraction"],4)) for p,m in pool[group].items()])
    print("parity",[(r["family"],r["tag_direction_mismatch"]) for r in parity])


if __name__=="__main__":
    folder=Path(__file__).resolve().parent
    parser=argparse.ArgumentParser();parser.add_argument("--prior",type=Path,default=folder.parent/"causal_rate_windows_20261128")
    parser.add_argument("--calibration-only",action="store_true");args=parser.parse_args()
    fit=load_fit(args.prior);s,c,limits,seeds=validate_calibration(folder,fit)
    print("calibrated D,Z mrad/s",limits,"rank",c["rank"],"of",c["retained_frames"])
    if not args.calibration_only:full(folder,fit,s,c,limits,seeds)
