"""用独立的因果最小二乘和物理配对差核验训练表、零输入归因、镜像弱速及原生回执。"""
import argparse
import importlib.util
import json
from pathlib import Path

import numpy as np


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def module(path):
    spec = importlib.util.spec_from_file_location(path.stem, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def wrapped(x):
    return np.arctan2(np.sin(x), np.cos(x))


def corrected(phase, raw, weights, dt):
    """用当前及过去的测量重建输出。偏置在第 k 帧仅累计到 k−1 帧，角度单位 rad。"""
    basis = np.column_stack((np.ones(len(phase)), np.cos(phase),np.sin(phase),np.cos(2*phase),np.sin(2*phase)))
    bias = basis @ weights
    return raw-np.r_[0.,np.cumsum(bias[:-1])*dt]


def close(a,b,tol=1e-8):
    assert np.allclose(a,b,rtol=0,atol=tol,equal_nan=True), np.nanmax(np.abs(np.asarray(a)-np.asarray(b)))


def check_train(folder,s,fit,project):
    v=read(folder/"timing65_training.json");t=np.array(v["t"]);dt=1/s["frame_rate_Hz"]
    assert v["revision"]==s["revision"] and len(t)==s["frames"] and 0<t[0]<dt
    close(np.diff(t),dt,1e-12)
    w=np.array(v["split_weights"])
    old=read(project/"research/three_angle_observation_20261115/split_bias_verification.json")
    close(w,next(q["calibration_rad_s"] for q in old["modes"] if q["mode"]=="tdm_shared"),1e-16)
    az=[];res=[];late=slice(s["epoch_starts_frame0"][-1],None)
    assert [x["beta_deg"] for x in v["rows"]]==s["angles_deg"]
    for row in v["rows"]:
        phase=np.array(row["az4"]);raw=np.array(row["raw_rad"])
        r=fit(t,corrected(phase,raw,w[:,1],dt),np.ones(len(t),bool),dt,[816])
        az.append(phase[late]);res.append(r[late,0].mean())
    ref=float(np.angle(np.exp(1j*az[len(az)//2]).mean()))
    mid=wrapped(np.array(az)-ref).mean(axis=1);ix=np.argsort(mid)
    close(ref,v["ref_rad"],1e-12);close(mid[ix],v["knots_rad"],1e-12);close(np.array(res)[ix],v["residual_mrad_s"],1e-9)
    close(np.array(s["angles_deg"])[ix],v["beta_order_deg"])
    print("Frozen phase table",np.round(np.array(v["residual_mrad_s"]),7),flush=True)
    return v,t,w


def phase_bias(az,tab):
    """所有新表查询只接受当帧的数字相位，插值域外保留待确认状态。"""
    phase=wrapped(az-tab["ref_rad"])
    bias=np.interp(phase,tab["knots_rad"],tab["residual_mrad_s"],left=np.nan,right=np.nan)
    return phase,bias


def cumulative_angle(phase,B):
    return np.r_[0.,np.cumsum(-wrapped(np.diff(phase))/(4*B))]


def rate_metric(v,d,truth):
    signed=np.sign(truth)
    return {"frames":len(v),"numeric_available":int(np.isfinite(v).sum()),
            "numeric_mean_mrad_s":float(v.mean()),"confirmed":(d!=0).sum(axis=0).tolist(),
            "correct":((d==signed)&(signed!=0)).sum(axis=0).tolist(),
            "wrong":((d==-signed)&(signed!=0)).sum(axis=0).tolist(),
            "pending":(d==0).sum(axis=0).tolist(),"false_zero":((d!=0)&(signed==0)).sum(axis=0).tolist()}


def analyze(folder,s,tab,t,weights,fit,release,D,Z):
    dt=1/s["frame_rate_Hz"];lengths=np.rint(np.array(s["windows_s"])/dt).astype(int)
    assert list(lengths)==[136,408,816]
    valid=np.ones(len(t),bool)
    epochs=[slice(a,b) for a,b in zip(s["epoch_starts_frame0"],s["epoch_stops_frame0_exclusive"])]
    splits=s["physical_splits_Hz"];angles=s["angles_deg"];arms=s["arms"]
    repetitions=len(s["paired_seeds"]); expected=set()
    for split in splits:
        for beta in angles:
            for arm in arms:
                for rep in range(1,(1 if arm=="clean" else repetitions)+1):
                    expected.add((split,beta,arm,rep))
    mean_signals={};grid_rows=[];held=[];for_native={};hold_design=set();fit_max=0.
    for prefix,file in (("grid","timing65_observations_0.json"),("grid","timing65_observations_50.json"),("hold","timing65_holdout.json")):
        data=read(folder/file)
        assert data["revision"]==s["revision"]
        for row in data["rows"]:
            beta=row["beta_deg"];split=row["split_Hz"];rep=row["rep"];arm=row["arm"];speed=row["speed_mrad_s"]
            cid=(split,beta,arm,rep)
            seeds=s["paired_seeds"] if prefix=="grid" else s["holdout_seeds"]
            assert row["seeds"]==seeds[rep-1] and row["clip_ticks"]==[0,0] and row["valid_frames"]==len(t)
            assert row["min_margin_V"]>0 and row["dither_LSB"]==(.5 if arm in ("dither","both") else 0.)
            close(row["noise_V"],80e-6 if arm in ("noise","both") else 0.,1e-14)
            motion,cv,az,raw=np.array(row["obs"],float).T
            assert len(raw)==len(t)
            close(raw,cumulative_angle(az,row["B"]),2e-12)
            angles_out=[raw,corrected(az,raw,weights[:,0],dt),corrected(az,raw,weights[:,1],dt)]
            rates_by_table=[fit(t,value,valid,dt,lengths) for value in angles_out]
            avg_by_table=np.stack([[rates[e].mean(axis=0) for e in epochs] for rates in rates_by_table],axis=2)
            close(avg_by_table,row["means_mrad_s"],1e-8)
            fit_max=max(fit_max,float(np.max(np.abs(avg_by_table-row["means_mrad_s"]))))
            matched=rates_by_table[1+int(split!=0)];v,base=release(matched,D,Z)
            _,bias=phase_bias(az,tab);adjusted=matched-bias[:,None];_,alt=release(adjusted,D,Z)
            dirs=np.column_stack((base,alt))
            assert np.array_equal([(dirs[e]>0).sum(axis=0) for e in epochs],row["positive"])
            assert np.array_equal([(dirs[e]<0).sum(axis=0) for e in epochs],row["negative"])
            assert np.array_equal([(~np.isfinite(bias[e])).sum() for e in epochs],row["outside"])
            if prefix=="grid":
                assert speed==0 and cid not in mean_signals and cid in expected
                assert round(1000*split)==int(file.rsplit("_",1)[1].split(".")[0])
                mean_signals[cid]=avg_by_table
                ref_speeds=[]
                for phase in (motion,cv):
                    ref=fit(t,cumulative_angle(phase,row["B"]),valid,dt,[816])
                    ref_speeds.append([float(ref[e].mean()) for e in epochs])
                grid_rows.append({"beta_deg":beta,"split_Hz":split,"rep":rep,"arm":arm,"means_mrad_s":avg_by_table.tolist(),
                                  "motion_cv_raw480_means":ref_speeds,"last_epoch_false":np.count_nonzero(dirs[epochs[-1]],axis=0).tolist()})
                if arm=="both" and rep==1 and (beta,split) in ((34.21875,.05),(55.78125,0.)):
                    for_native[(beta,split)]=(matched,dirs)
            else:
                assert (beta,speed,rep) not in hold_design and arm=="both" and split==.05
                hold_design.add((beta,speed,rep));metrics={}
                for name,e in (("last_second",epochs[-1]),("last_three_seconds",slice(1700,6800))):
                    assert np.isfinite(v[e]).all()
                    metrics[name]=rate_metric(v[e],dirs[e],speed)
                    metrics[name].update(supported=int(np.isfinite(bias[e]).sum()),
                                         adjusted_means=np.nanmean(adjusted[e,1:],axis=0).tolist(),
                                         original_means=matched[e,1:].mean(axis=0).tolist())
                held.append({"beta_deg":beta,"speed_mrad_s":speed,"rep":rep,"metrics":metrics})
        del data
    assert set(mean_signals)==expected and len(grid_rows)==140
    assert hold_design=={(b,v,r) for b in s["holdout_angles_deg"] for v in s["holdout_speeds_mrad_s"] for r in (1,2)}
    # 同一初角、种子及时间窗的四个扰动臂做差。无随机源的基准只跑一遍。
    def cell(split,beta,arm,rep):
        return mean_signals[(split,beta,arm,1 if arm=="clean" else rep)]
    def avg(split,beta,arm):
        return np.mean([cell(split,beta,arm,r) for r in range(1,repetitions+1)],axis=0)
    def summary(x):
        data=np.asarray(x);by_angle=data.mean(axis=1)
        return {"by_angle":by_angle.tolist(),"rms_of_angle_means":float(np.sqrt(np.mean(by_angle**2))),
                "rms_all_pairs":float(np.sqrt(np.mean(data**2))),"pair_min":float(data.min()),"pair_max":float(data.max())}
    factors={};angle_rows=[]
    for split in splits:
        col=1+int(split!=0);effects={k:[] for k in ("noise_minus_clean","dither_minus_clean","interaction","both_minus_clean")}
        for beta in angles:
            terms=[np.array([cell(split,beta,arm,r)[-1,2,col] for r in range(1,repetitions+1)]) for arm in arms]
            clean,noise,dither,both=terms
            for k,arr in zip(effects,(noise-clean,dither-clean,both-noise-dither+clean,both-clean)):
                effects[k].append(arr)
            for arm in ("clean","both"):
                v=avg(split,beta,arm)
                angle_rows.append({"split_Hz":split,"beta_deg":beta,"arm":arm,"raw480_epochs":v[:,2,0].tolist(),
                                   "matched480_epochs":v[:,2,col].tolist(),"matched240_epochs":v[:,1,col].tolist()})
        factors[str(round(1000*split))]={k:summary(x) for k,x in effects.items()}
    # 物理频差与观测表交叉，逐角分开计算真实对象变化、补偿表变化以及相互作用。
    crossed={}
    for arm in ("clean","both"):
        contrasts={k:[] for k in ("raw_physical","physical_fixed_table0","table_change_at0","table_change_at50","interaction","matched_change")}
        for beta in angles:
            z=np.array([cell(0,beta,arm,r)[-1,2,:] for r in range(1,repetitions+1)])
            f=np.array([cell(.05,beta,arm,r)[-1,2,:] for r in range(1,repetitions+1)])
            phys=f[:,1]-z[:,1];at0=z[:,2]-z[:,1];at50=f[:,2]-f[:,1];total=f[:,2]-z[:,1]
            close(total,phys+at50)
            for k,arr in zip(contrasts,(f[:,0]-z[:,0],phys,at0,at50,at50-at0,total)):
                contrasts[k].append(arr)
        crossed[arm]={k:summary(x) for k,x in contrasts.items()}
    hold=score_holdout(held,s)
    quantization=score_quantization(read(folder/"timing65_quantization.json"),s,t,weights,fit,mean_signals)
    native=score_native(read(folder/"timing65_native.json"),s,tab,t,weights,fit,release,D,Z,for_native)
    dac_native=check_dac_native(folder,s,t,weights,fit,release,D,Z)
    result={"revision":s["revision"],"physical_baseline_commit":s["baseline"],"protocol_commit":"ecea8a4","training_commit":"2b3c684",
            "angles_deg":angles,"epoch_starts_frame0":s["epoch_starts_frame0"],"grid_trajectories":len(grid_rows),
            "grid_frames":len(t)*len(grid_rows),"holdout_trajectories":len(held),"holdout_frames":len(t)*len(held),
            "max_matlab_python_epoch_delta_mrad_s":fit_max,"angle_scan":angle_rows,"disturbance_effects_mrad_s":factors,
            "split_table_effects_mrad_s":crossed,"holdout":hold,"native":native,"posthoc_quantization":quantization,
            "practical_dac_native":dac_native,
            "grid_rows":grid_rows,"holdout_rows":held}
    (folder/"timing65_scoreboard.json").write_text(json.dumps(result,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
    print("Checked",len(grid_rows),"grid +",len(held),"holdout;",len(native["runs"]),"native; reference delta",fit_max)


def score_holdout(held,s):
    """按全部可评分帧计数，同时报告静止误宣向、真实弱速正确覆盖与同种子正负配对增益。"""
    result={}
    for epoch in ("last_second","last_three_seconds"):
        groups={}
        for name,signs in (("zero",(0,)),("positive",(1,)),("negative",(-1,)),("weak",(-1,1))):
            rows=[r["metrics"][epoch] for r in held if np.sign(r["speed_mrad_s"]) in signs]
            agg={k:np.sum([x[k] for x in rows],axis=0).tolist() for k in (
                "frames","numeric_available","supported","correct","wrong","pending","confirmed","false_zero")}
            agg["trajectories"]=len(rows);den=agg["frames"]
            agg["correct_fraction"]=(np.asarray(agg["correct"])/den).tolist()
            agg["false_zero_fraction"]=(np.asarray(agg["false_zero"])/den).tolist()
            groups[name]=agg
        gains=[]
        for beta in s["holdout_angles_deg"]:
            for rep in (1,2):
                rows={r["speed_mrad_s"]:r["metrics"][epoch] for r in held if r["beta_deg"]==beta and r["rep"]==rep}
                gains.append({"beta_deg":beta,"rep":rep,**{key:((np.asarray(rows[.01][key])-rows[-.01][key])/.02).tolist()
                                                          for key in ("original_means","adjusted_means")}})
        result[epoch]={"groups":groups,"paired_gains":gains}
    return result


def score_quantization(data,s,t,w,fit,grid):
    """复算真实 0 和 50 mHz 下的量化步长干预，并核对 16/14 位基线与主扫描完全复现。"""
    assert data["revision"]==s["revision"]
    dt=1/s["frame_rate_Hz"];ok=np.ones(len(t),bool)
    epochs=[slice(a,b) for a,b in zip(s["epoch_starts_frame0"],s["epoch_stops_frame0_exclusive"])]
    cases=[];design=set();rails=[];step16_14=np.array([2/65536,1/16384])
    for r in data["rows"]:
        beta=r["beta_deg"];split=r["split_Hz"];a=r["adc_bits"];d=r["dac_bits"]
        design.add((beta,split,a,d));assert r["clip_ticks"]==[0,0]
        close(r["steps_V"],step16_14/np.exp2([a-16,d-14]),1e-18);rails.append(r["rail_limits_V"])
        motion,cv,az,raw=np.asarray(r["obs"]).T;close(raw,cumulative_angle(az,r["B"]),2e-12)
        value=corrected(az,raw,w[:,int(split!=0)],dt);rates=fit(t,value,ok,dt,[136,408,816])
        means=np.asarray([rates[e].mean(axis=0) for e in epochs]);close(means,r["means_mrad_s"])
        if (a,d)==(16,14):close(means,grid[split,beta,"clean",1][:,:,1+int(split!=0)],1e-10)
        raw_nodes=[fit(t,ang,ok,dt,[816])[epochs[-1]].mean() for ang in
                   (cumulative_angle(motion,r["B"]),cumulative_angle(cv,r["B"]),raw)]
        cases.append({"beta_deg":beta,"split_Hz":split,"adc_bits":a,"dac_bits":d,"late_matched480_mrad_s":float(means[-1,2]),
                      "late_raw_motion_cv_adc_mrad_s":raw_nodes,"matched480_epochs":means[:,2].tolist()})
    assert design=={(b,p,a,d) for b in (34.21875,55.78125) for p in (0.,.05) for a in (16,32) for d in (14,32)}
    assert len(cases)==16 and np.array_equal(np.array(rails),np.tile(rails[0],(16,1)))
    return cases


def score_native(n,s,tab,t,w,fit,release,D,Z,fast):
    """先核验原生模型自己的观测和查表，再比较 MATLAB 与原生分别闭环产生的波形。"""
    assert n["revision"]==s["revision"] and n["fixture_count"]==19
    runs=[];dt=1/s["frame_rate_Hz"];valid=np.ones(len(t),bool)
    for r in n["runs"]:
        key=(r["beta_deg"],r["split_Hz"]);assert key in fast and r["clip_ticks"]==[0,0]
        close(t,r["t"],1e-12)
        az=np.array(r["az4"]);raw=np.array(r["raw_rad"]);rates=np.asarray(r["rates"],float)
        clean=corrected(az,raw,w[:,int(key[1]!=0)],dt)
        close(rates,fit(t,clean,valid,dt,[136,408,816]))
        direct=fit(t,raw,valid,dt,[408,816]);diag=np.asarray(r["diag"],float)
        close(diag,np.c_[direct,direct[:,1]-rates[:,2],rates[:,2]])
        phase,bias=phase_bias(az,tab);log=np.asarray(r["lookup"],float)
        close(log[:,0],phase);close(log[:,1],np.isfinite(bias));close(log[:,2],bias)
        _,base=release(rates,D,Z);_,alt=release(rates-bias[:,None],D,Z)
        assert np.array_equal(base,r["base"]) and np.array_equal(alt,log[:,3:7])
        a,d=fast[key];own=np.c_[base,alt];diff=own!=d
        e=slice(5100,6800)
        runs.append({"beta_deg":key[0],"split_Hz":key[1],"frames":len(t),"own_logic_exact":True,
                     "own_max_delta_mrad_s":r["own_max_delta_mrad_s"],"rate_max_differences_mrad_s":np.nanmax(np.abs(a-rates),axis=0).tolist(),
                     "direction_mismatches_by_port":diff.sum(axis=0).tolist(),"distinct_mismatch_frames":int(diff.any(axis=1).sum()),
                     "late_fast_native_mean480_mrad_s":[float(a[e,2].mean()),float(rates[e,2].mean())],
                     "late_fast_false_counts":np.count_nonzero(d[e],axis=0).tolist(),"late_native_false_counts":np.count_nonzero(own[e],axis=0).tolist()})
    assert {r["split_Hz"] for r in runs}=={0,.05}
    return {"fixture_count":n["fixture_count"],"runs":runs}


def check_dac_native(folder,s,t,w,fit,release,D,Z):
    """在同一留出静止轨迹上核验两种实际 DAC 步长、原有量程、完整帧数及冻结方向门。"""
    n=read(folder/"timing65_dac_native.json");fast=read(folder/"timing65_dac_bits.json")
    dt=1/s["frame_rate_Hz"];valid=np.ones(len(t),bool);late=slice(5100,6800);out=[]
    assert n["revision"]==s["revision"] and [r["dac_bits"] for r in n["rows"]]==[14,16]
    assert n["rows"][0]["dac_rails_V"]==n["rows"][1]["dac_rails_V"];close(fast["t"],t,1e-12)
    for r in n["rows"]:
        bits=r["dac_bits"];key=(bits,1,s["holdout_angles_deg"][0],0)
        src=next(row for row in fast["rows"] if (row["dac_bits"],row["rep"],row["beta_deg"],row["speed_mrad_s"])==key)
        assert (bits,r["rep"],r["beta_deg"],r["speed_mrad_s"])==key and r["clip_ticks"]==[0,0]
        assert r["seeds"]==s["holdout_seeds"][0] and r["dac_step_V"]==2.**-bits
        close(r["t"],t,1e-12);az=np.array(r["az4"]);raw=np.array(r["raw_rad"]);close(raw,cumulative_angle(az,src["B"]),2e-12)
        nr=np.asarray(r["rates"],float);close(nr,fit(t,corrected(az,raw,w[:,1],dt),valid,dt,[136,408,816]))
        _,nd=release(nr,D,Z);assert np.array_equal(nd,r["direction"])
        faz=np.asarray(src["az4"]);fr=fit(t,corrected(faz,cumulative_angle(faz,src["B"]),w[:,1],dt),valid,dt,[136,408,816])
        _,fd=release(fr,D,Z)
        out.append({"dac_bits":bits,"frames":len(t),"steady_frames":1700,"native_false":np.count_nonzero(nd[late],axis=0).tolist(),
                    "fast_false":np.count_nonzero(fd[late],axis=0).tolist(),"own_input_exact":True,
                    "rate_max_delta_mrad_s":np.nanmax(np.abs(fr-nr),axis=0).tolist(),
                    "direction_mismatches":np.count_nonzero(nd!=fd,axis=0).tolist()})
    return out


def main():
    folder=Path(__file__).resolve().parent
    parser=argparse.ArgumentParser()
    parser.add_argument("--project",type=Path,default=folder.parents[1]);parser.add_argument("--training-only",action="store_true")
    args=parser.parse_args();project=args.project;research=project/"research"
    s=read(folder/"timing65_protocol.json")
    fit=module(research/"causal_rate_windows_20261128/check_timing59.py").fit
    tab,t,w=check_train(folder,s,fit,project)
    if not args.training_only:
        release=module(research/"matched_direction_windows_20261130/check_timing62.py").release
        gates=read(research/"matched_direction_windows_20261130/timing62_calibration.json")
        analyze(folder,s,tab,t,w,fit,release,np.array(gates["D"]),np.array(gates["Z"]))


if __name__=="__main__":
    main()
