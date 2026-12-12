"""复核已有 #80 波形的参考可用性、同值陈旧故障、角度输出与生成器时标。
仅使用 Python 3.10+、NumPy 和主仓已有 guard80。保留原始文件。大波形依赖本地副本。
用法 python -B review_observation.py [HRG_WA目录]，输出到本脚本旁。
"""
from pathlib import Path
import sys, hashlib, json
import numpy as np
sys.dont_write_bytecode=True
here=Path(__file__).resolve().parent
root=Path(sys.argv[1]) if len(sys.argv)>1 else here.parent.parent
if not (root/'research/guard_joint_rtl_20261210').is_dir():
    root=Path('G:/学习资料/HRG/HRG_WA')
pd=root/'research/guard_joint_rtl_20261210'
sys.path.insert(0,str(pd))
from guard80 import estimate80
def read(p):
    return json.loads(p.read_bytes())
def sha(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()
calfile=pd.parent/'prl_serial_soc_20261208/timing76_fit.json'
cal=read(calfile)
score=read(pd/'timing80_score.json')
assert sha(calfile)==score['calibration_sha256']
hz=1700
out={'input_sha256':{p.name:sha(p) for p in [calfile,pd/'guard80.py',pd/'timing80_protocol.json']},
     'units':'角误差 µrad，角速度 µrad/s，时间 s，频差 mHz，计数单位为帧；下标从零起算',
     'notes':'合成参考敏感性回放，无参数重拟合。稳态取五段各自末1 s，计算角误差使用2 s为同一零点至12 s前最后一帧，含拒发帧。','datasets':{}}
# 由冻结拟合表直接扫描静态姿态灵敏度。动态窗内必须用真实轨迹更新分母。
beta=np.arange(90000)/1000.
az=4*np.deg2rad(beta)
g=np.asarray(cal['s3'])
sens=np.column_stack((np.ones_like(az),np.cos(az),np.sin(az),np.cos(2*az),np.sin(2*az))) @ ((g[:,2]-g[:,0])/12.)
def crossings(test):
    return (beta[np.flatnonzero(np.diff(test))]+0.0005).round(4).tolist()
out['frozen_s3']={'grid_deg':.001,'zeros_deg':crossings(sens<0),
  'below_min_edges_deg':crossings(abs(sens)<cal['min_sensitivity']),
  'below_standalone_edges_deg':crossings(abs(sens)<cal['taper_high_sensitivity']),
  's_over_min':{str(a):float(sens[round(a*1000)]/cal['min_sensitivity']) for a in [9.125,9.375,9.625,10.6,19.125,30.375]}}
for block,name in enumerate(('timing80_b1_base','timing80_b2_real_pulse','timing80_b3_real_step'),1):
    meta=read(pd/(name+'.json'))
    binfile=pd/(name+'.bin')
    assert sha(binfile)==meta['bin_sha256']
    out['input_sha256'][binfile.name]=sha(binfile)
    n=meta['frames']
    samples=np.fromfile(binfile,dtype='<f8').reshape(12,3,n)
    t=np.arange(n)/hz
    edges=(np.array(meta['motion_segments_s'])*hz).astype(int)
    omega=np.repeat(meta['motion_profile_mrad_s'],np.diff(edges))*1e-3
    segs=[slice(e-hz,e) for e in edges[1:]]
    tail_static=np.zeros(n,dtype=bool)
    for j in (2,4):tail_static[segs[j]]=True
    # 分别复刻 Python 最近偶数舍入与 MATLAB 正数半值上取。仅改变合成参考生成器。
    base=(46.5+0.5*t)*4
    event=np.zeros(n)
    if block==2:event=1.5*(((t>=3)&(t<3.25)).astype(float)-((t>=7.25)&(t<7.50)))
    if block==3:event=1.5*((t>=3)&(t<7.25))
    py=np.round(base)/4+event
    mat=np.floor(base+0.5)/4+event
    ix=np.arange(212,n,425)
    noise=np.random.default_rng(800101+1000*block).normal(0,30e-6,len(ix))
    def reference(split):
        phases=np.r_[0.,np.cumsum(split[:-1])]*(2*np.pi/(1000*hz))
        values=phases[ix]+noise
        f=np.full(n,50.)
        for j,k in enumerate(ix[1:]):
            f[k:k+425]=(values[j+1]-values[j])*hz*1000/(2*np.pi*425)
        return f
    f=reference(py)
    # 从 3 s 之后首个参考端点开始保持旧值，valid 仍为真。另测相同时间明确断流。
    start=int(ix[np.searchsorted(ix,3*hz)])
    assert start==5312
    valid=np.ones(n,dtype=bool)
    cases={'nominal':(f,valid),'matlab_round':(reference(mat),valid),
           'cold_valid_only':(f,np.arange(n)>=ix[1]),
           'stale':(np.where(np.arange(n)>=start,f[start-1],f),valid),
           'flagged_loss':(f,np.arange(n)<start),'no_reference':(f,np.zeros(n,bool))}
    group=out['datasets'][name]=dict(grid_mismatch_frames=np.where(py!=mat)[0].tolist(),
          max_ref_grid_error_mHz=float(np.max(abs(reference(mat)-f))),first_bad_index=start,stale_value_mHz=float(f[start-1]),cases={})
    baseline=[]
    for case,(freq,ok) in cases.items():
        rows=[]
        for ri,(entry,(az,s3,ph2)) in enumerate(zip(meta['rows'],samples)):
            pol=entry['polarity']
            da=np.diff(az)
            raw=np.r_[0.,np.cumsum(-np.arctan2(np.sin(da),np.cos(da))/(4*meta['B']))]
            res=estimate80(az,s3,ph2,freq,ok,raw,cal,z_thr=meta['D'][1],d_thr=meta['Z'][1][0])
            d=res['direction'];ready=res['ready'];a=res['corr_ang']
            if case=='nominal':baseline.append(d)
            expected=np.r_[0.,np.cumsum(pol*omega[:-1])]/hz
            err=(a-expected)*1e6
            err=err[edges[1]:]-err[edges[1]]
            hits=np.flatnonzero(ready)
            rec={'initial_beta_deg':entry['angle'],'pol':pol,'first_ready':int(hits[0]) if len(hits) else None,
                 'changed_direction':int((d!=baseline[ri]).sum()),
                 'stale_or_loss_ref_use':int(res['ref_use'][start:].sum()),
                 'isolated':int(res['ref_isolated'][start:].sum()),
                 'blocked':int((~ready[start:]).sum()),
                 'angle_end_urad':float(err[-1]),'angle_abs_peak_urad':float(np.max(np.abs(err))),
                 'static_false_tail':int(((d!=0)&tail_static).sum()),
                 'absolute_rate_peak_static_urad_s':float(abs(res['rate480'][tail_static]).max()*1000),
                 'motion_correct_tail':sum(int((d[segs[j]]==target*pol).sum()) for j,target in [(1,1),(3,-1)]) if pol else 0,
                 'reverse_after_2s':int(((d*omega*pol)<0).sum())}
            rows.append(rec)
        group['cases'][case]=rows
        print(name,case,'|',*(sum(r[k] for r in rows) for k in ['changed_direction','blocked','static_false_tail','motion_correct_tail','reverse_after_2s']),
              '|',*(round(r['angle_end_urad'],3) for r in rows[::3]),'|',*(r['first_ready'] for r in rows[::3]))
(here/'review_observation.json').write_text(json.dumps(out,ensure_ascii=False,indent=2,allow_nan=False)+'\n',encoding='utf-8',newline='\n')
