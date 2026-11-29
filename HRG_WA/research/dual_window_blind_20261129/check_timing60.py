"""独立重算因果窗口和四个发布位。匿名记录验完后解盲，逐个机会计入正确、错误或拒发。"""
import argparse
from collections import defaultdict
import hashlib
import importlib.util
import json
from pathlib import Path

import numpy as np


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def input_levels(s, k):
    """独立叠加三个物理阶跃或限斜率变化；e 是施加首个新档位的零基物理帧。"""
    f=np.arange(s["frames"])
    e=np.array(s["event_base_frames_0"])+np.mod(k*np.array(s["event_stride_frames"]),s["event_modulus_frames"])
    slot=(k-1)%7
    family=("step","step","ramp","ramp","low_step","low_step","zero")[slot]
    direction=(1,-1,1,-1,1,-1,0)[slot]
    amplitude=round(s["low_amplitude_mrad_s"]/s["speed_increment_mrad_s"]) if family=="low_step" else s["rate_grid_radius"]
    scale=direction*amplitude
    level=np.zeros(len(f),dtype=int)
    for event, delta in zip(e,(scale,-2*scale,scale)):
        if family=="ramp":
            level+=int(np.sign(delta))*np.clip(f-event+1,0,abs(delta))
        else:
            level+=(f>=event)*delta
    return level,e,family,direction,amplitude


def decisions(pair,neutral):
    """用数值符号与绝对阈值重建状态，各门输出的值来自同一帧长窗。"""
    valid=np.isfinite(pair); both=valid.all(axis=1)
    same=np.sign(pair[:,0])==np.sign(pair[:,1])
    quiet=(np.abs(pair)<=neutral).all(axis=1)
    accepted=np.column_stack((valid,both&same,both&(same|quiet)))
    rate=pair[:,[0,1,1,1]].copy();rate[~accepted]=np.nan
    return accepted,rate


def metrics(values,truth,mask,limit,long_rate):
    """分母包括未发布帧，以免通过大量拒发造成表观准确率改善。"""
    v=values[mask]; ref=truth[mask]; long=long_rate[mask]
    ok=np.isfinite(v);nz=ref!=0; wrong=ok & nz & (np.sign(v)!=np.sign(ref))
    out=ok & (np.abs(v-ref)>limit)
    good=ok & ~wrong & ~out
    long_ok=np.isfinite(long) & ((~nz)|(np.sign(long)==np.sign(ref))) & (np.abs(long-ref)<=limit)
    return dict(opportunities=len(v),issued=int(ok.sum()),withheld=int((~ok).sum()),
                direction_correct_issued=int((ok&nz&~wrong).sum()),wrong_direction_issued=int(wrong.sum()),
                tolerance_fail=int(out.sum()),passed=int(good.sum()),acceptable_long_withheld=int((~ok & long_ok).sum()),
                squared_error_sum=float(np.sum((v[ok]-ref[ok])**2)))


def recovery(rate,truth,first,stop,t,dt,limit,dwell):
    """从真实新符号第一帧的物理起点计时，拒发将打断连续达标计数。"""
    v=rate[first:stop];ref=truth[first:stop]; ok=np.isfinite(v) & (np.sign(v)==np.sign(ref))
    passed=ok & (np.abs(v-ref)<=limit)
    runs=np.lib.stride_tricks.sliding_window_view(passed,dwell).all(axis=1)
    def when(ix):
        return round(float(1000*(t[first+ix]-first*dt)),6)
    sign=np.flatnonzero(ok); confirmations=np.flatnonzero(runs)
    return {"first_correct_ms":when(sign[0]) if len(sign) else None,
            "sustained_confirm_ms":when(confirmations[0]+dwell-1) if len(confirmations) else None}


def pool(records):
    result={key:sum(x[key] for x in records) for key in records[0] if key not in ("first_correct_ms","sustained_confirm_ms")}
    result["traces"]=len(records);n=result["opportunities"]
    result["coverage"]=result["issued"]/n;result["direction_correct_per_opportunity"]=result["direction_correct_issued"]/n
    result["wrong_direction_per_opportunity"]=result["wrong_direction_issued"]/n
    result["rms_issued_mrad_s"]=(result.pop("squared_error_sum")/result["issued"])**.5 if result["issued"] else None
    for key in ("first_correct_ms","sustained_confirm_ms"):
        if key in records[0]:
            values=[x[key] for x in records if x[key] is not None]
            result[key]={"n":len(values),"median":float(np.median(values)) if values else None,
                         "min":min(values,default=None),"max":max(values,default=None)}
    return result


def main(folder,prior):
    spec=importlib.util.spec_from_file_location("previous_window_checks",prior/"check_timing59.py")
    previous=importlib.util.module_from_spec(spec);spec.loader.exec_module(previous)
    s=read(folder/"timing60_protocol.json"); blind=read(folder/"timing60_blind.json")
    # 哈希用冻结文本的 LF 换行表示，在 Git 自动转换换行符的 Windows 工作区也可复核。
    def digest(name):
        return hashlib.sha256((folder/name).read_text(encoding="utf-8").encode("utf-8")).hexdigest()
    hashes={name:digest(name) for name in ("timing60_protocol.json","timing60_publish.m")}
    assert list(hashes.values())==["0a50e2a2d525f97dc530d0433aa10ab138c4019d8ab4830df2d502c7932c0457",
                                   "a6ed88d784f71242a685571547939e5c56e36244898f271d3fd25dcf199db9a1"]
    dt=1/s["frame_rate_Hz"]; t=np.array(blind["frame_time_s"],float);frames=np.arange(len(t));windows=s["window_frames"]
    assert len(t)==s["frames"] and 0<t[0]<dt and np.allclose(t,t[0]+frames*dt,rtol=0,atol=1e-12)
    estimates={};max_fit_error=0.;invalid=0;clips=[0,0]
    for row in blind["rows"]:
        assert set(row)=={"id","angle_rad","candidate_valid","rate_mrad_s","publish_bits","adc_clip_ticks","dac_clip_ticks"}
        angle=np.asarray(row["angle_rad"]);valid=np.asarray(row["candidate_valid"],bool);pair=np.array(row["rate_mrad_s"],float)
        rebuilt=previous.fit(t,angle,valid,dt,windows)
        assert np.array_equal(np.isfinite(pair),np.isfinite(rebuilt))
        error=float(np.nanmax(np.abs(pair-rebuilt)));assert error<1e-7;max_fit_error=max(max_fit_error,error)
        accept,rate=decisions(pair,s["neutral_mrad_s"])
        assert np.array_equal(accept@np.array([1,2,4,8]),row["publish_bits"])
        assert row["id"] not in estimates;estimates[row["id"]]=(rate,accept)
        invalid+=int((~valid).sum());clips[0]+=row["adc_clip_ticks"];clips[1]+=row["dac_clip_ticks"]
    assert set(estimates)==set(range(1,57)) and not invalid and clips==[0,0]

    # 此处才读单独存放的解盲键，冻结的 MATLAB 发布函数和上述匿名复算均无法读取真值。
    key=read(folder/"timing60_key.json"); native=read(folder/"timing60_native.json")
    assert s["revision"]==key["revision"]==blind["revision"]==native["revision"]
    policies=s["policies"];groups=defaultdict(lambda:defaultdict(list));per_case=[];ids=set();design=set();native_result=None
    limit=s["absolute_limit_mrad_s"]; dwell=s["dwell_frames"]
    for label in key["rows"]:
        id_=label["id"];k=label["sequence"];assert id_ not in ids;ids.add(id_)
        beta=label["beta_deg"];offset=tuple(label["offset_16"])
        assert (k,beta,offset) not in design;design.add((k,beta,offset))
        level,e,family,polarity,amp=input_levels(s,k);truth=level*s["speed_increment_mrad_s"]
        assert (family,polarity,(k-1)//7+1)==(label["family"],label["polarity"],label["rep"])
        assert np.array_equal(e,label["event_frame0"])
        assert np.array_equal(np.asarray(s["seeds_base"])+k*np.asarray(s["seeds_stride"]),label["seeds"])
        rate,accept=estimates[id_]
        masks={}; first=None
        if family=="zero":
            masks["zero_steady"]=frames>=s["zero_only_skip_frames"]
        else:
            at=np.flatnonzero((frames>=e[1]) & (polarity*level<0));assert len(at)
            first=int(at[0]);h=s["reverse_horizon_frames"]
            masks[family+"_reverse"]=(frames>=first)&(frames<first+h)
            settled=np.zeros(len(t),bool)
            for start,end,target in [(e[0],e[1],polarity*amp),(e[1],e[2],-polarity*amp)]:
                final=int(np.flatnonzero((frames>=start)&(frames<end)&(level==target))[0])
                settled|=(frames>=final+s["plateau_settle_frames"])&(frames<end)
            assert settled.any();masks[family+"_settled"]=settled
        details={}
        for group,mask in masks.items():
            details[group]={}
            for j,policy in enumerate(policies):
                record=metrics(rate[:,j],truth,mask,limit,rate[:,1])
                if group.endswith("_reverse"):
                    record.update(recovery(rate[:,j],truth,first,e[2],t,dt,limit,dwell))
                groups[group][policy].append(record);details[group][policy]=record
        per_case.append({"id":id_,"family":family,"polarity":polarity,"rep":label["rep"],"metrics":details})
        if (k,beta,offset)==(native["sequence"],native["beta_deg"],tuple(native["offset_16"])):
            assert native_result is None
            nr=np.array(native["release_rate_mrad_s"],float)
            # 分别检验同一输入上的门控等价，以及各自闭环运行的端到端差异。全轨逐位差异如实入账。
            native_mask,native_expected=decisions(nr[:,:2],s["neutral_mrad_s"])
            assert np.array_equal(nr,native_expected,equal_nan=True)
            assert np.array_equal(native_mask@np.array([1,2,4,8]),native["publish_bits"])
            assert np.array_equal(native["physical_level"],level+s["rate_grid_radius"]+1)
            assert np.max(np.abs(np.asarray(native["time_s"])-t))<1e-12
            delta=np.nanmax(np.abs(nr-rate),axis=0)
            assert native["gate_unit_cases"]==13 and np.all(np.asarray(native["clip_ticks"])==0)
            mask=masks["ramp_reverse"]; wrong_ref=accept & (np.sign(rate)!=np.sign(truth[:,None]))
            wrong_native=np.isfinite(nr)&(np.sign(nr)!=np.sign(truth[:,None]))
            mismatch=native_mask!=accept; ids_diff=np.flatnonzero(mismatch.any(axis=1))
            differences=[{"frame0":int(i),"time_s":float(t[i]),"truth_mrad_s":float(truth[i]),
                          "fast_pair":rate[i,:2].tolist(),"native_pair":nr[i,:2].tolist(),
                          "fast_mask":accept[i].tolist(),"native_mask":native_mask[i].tolist()} for i in ids_diff]
            native_result={"blind_id":id_,"max_rate_delta_mrad_s":delta.tolist(),
                           "gate_on_own_inputs_exact":True,"equal_publish_masks":not bool(len(differences)),
                           "mismatch_frames":differences,"mismatch_counts_by_policy":mismatch.sum(axis=0).tolist(),
                           "reversal_mask_differences":int(mismatch[mask].sum()),
                           "equal_reversal_direction_flags":bool(np.array_equal(wrong_ref[mask],wrong_native[mask])),
                           "physical_ticks":native["physical_ticks"],"gate_unit_cases":native["gate_unit_cases"]}
    expected_design={(k,a,tuple(o)) for k in range(1,15) for a in s["angles_deg"] for o in s["offset_16"]}
    assert ids==set(estimates) and design==expected_design and native_result
    grouped={g:{p:pool(rows) for p,rows in pg.items()} for g,pg in groups.items()}
    assert all(grouped[f+"_reverse"]["long240"]["opportunities"]==16*s["reverse_horizon_frames"] for f in ("step","ramp","low_step"))
    screens={}
    for p in policies:
        tests={g+"_fewer_wrong":grouped[g][p]["wrong_direction_issued"]<grouped[g]["long240"]["wrong_direction_issued"]
               for g in ("step_reverse","ramp_reverse")}
        tests["static_zero_coverage"]=grouped["zero_steady"][p]["coverage"]>=s["coverage_screen"]
        tests["weak_rate_correct_coverage"]=grouped["low_step_settled"][p]["direction_correct_per_opportunity"]>=s["coverage_screen"]
        screens[p]={"criteria":tests,"passes_all":all(tests.values())}
    board={"frozen_commit":"f994a3e","frozen_hashes":hashes,"n_trajectories":len(ids),"frames_per_trajectory":len(t),
           "window_recompute_max_delta_mrad_s":max_fit_error,"invalid_candidates":invalid,"clip_ticks":clips,
           "native":native_result,"groups":grouped,"screen":screens,"per_case":per_case}
    (folder/"timing60_scoreboard.json").write_text(json.dumps(board,ensure_ascii=False,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
    for g in ("step_reverse","ramp_reverse","low_step_settled","zero_steady"):
        print(g,[(p,x["wrong_direction_issued"],round(x["coverage"],4),round(x["direction_correct_per_opportunity"],4)) for p,x in grouped[g].items()])
    print("native mask mismatches",native_result["mismatch_counts_by_policy"],"rate deltas",native_result["max_rate_delta_mrad_s"],
          "screens",{p:x["passes_all"] for p,x in screens.items()})


def verify_code_trace(folder):
    """独立核对首次速率分叉以前的逐码计数、相邻码边界与真实电压方向。"""
    trace=read(folder/"timing60_trace.json"); board=read(folder/"timing60_scoreboard.json")
    assert trace["blind_id"]==board["native"]["blind_id"]
    assert trace["scalar_codes_per_converter"]==2*800*trace["prefix_frames"]
    hits=[r for r in trace["converters"] if r["mismatched_scalar_codes"]]
    first=min(hits,key=lambda r:r["first_tick0"])
    assert first["name"]==trace["earliest_converter"] and first["first_tick0"]==trace["earliest_tick0"]
    assert first["first_frame0"]<=trace["first_rate_delta_above_1e_8_frame0"]==trace["prefix_frames"]-1
    assert abs(first["fast_code"]-first["native_code"])==1
    step=2/(2**16) if first["name"]=="ADC" else 1/(2**14)
    edge=(first["fast_code"]+first["native_code"])/2
    for chain in ("fast","native"):
        residual=first[chain+"_input_V"]/step-edge
        assert abs(residual-first[chain+"_minus_threshold_LSB"])<1e-8
        assert np.sign(residual)==np.sign(first[chain+"_code"]-edge) or residual==0
    assert first["fast_minus_threshold_LSB"]*first["native_minus_threshold_LSB"]<=0


if __name__=="__main__":
    folder=Path(__file__).resolve().parent
    parser=argparse.ArgumentParser();parser.add_argument("--prior",type=Path,default=folder.parent/"causal_rate_windows_20261128")
    parser.add_argument("--observations-only",action="store_true",help="只复算盲测和门控，跳过补充的量化边界探针核验")
    args=parser.parse_args();main(folder,args.prior)
    if not args.observations_only:verify_code_trace(folder)
