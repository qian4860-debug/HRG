"""双向频漂和低速镜像。只在评分和合成参考端使用真值，真实输入留在闭环外。"""
from pathlib import Path
import sys, json, hashlib, itertools
import numpy as np

here=Path(__file__).resolve().parent
base=Path(sys.argv[1]) if len(sys.argv)>1 else here.parent
prior=base/'prl_serial_soc_20261208'
sys.path[:0]=[str(prior),str(base/'dac_drive_trace_20261202')]
import check_timing76 as ref
import check_timing66 as common

def save(name,x):
    (here/name).write_text(json.dumps(x,indent=2,allow_nan=False)+'\n',encoding='utf-8',newline='\n')

p=ref.read_json(here/'timing77_protocol.json')
cal=ref.read_json(prior/'timing76_fit.json')
hz=p['hz'];n=p['seconds']*hz;t=np.arange(n)/hz
assert hz==1700 and n==54400
edges=np.array(p['motion_s'])*hz
motion=np.repeat(np.sign(p['motion_mrad_s']).astype(int),np.diff(edges))
idx=np.floor(t/p['node_period_s']+.5).astype(int)
nt=np.arange(idx.max()+1)*p['node_period_s']
nodes=np.column_stack([np.interp(nt,p['knot_s'],p[k]) for k in ('common_mHz','split_mHz')])
df,truth=nodes[idx].T
# 同一批独立差相样本。故障删除8到12秒的实际观测端点，丢失后必须重新积累两个有效端点。
samples,phase=ref.phase_sensor(truth,770500)
bad=(samples>=8*hz)&(samples<12*hz)
fault=phase.copy();fault[bad]=np.nan
refs={'normal':ref.from_reference(n,samples,phase),'gap':ref.from_reference(n,samples,fault),'none':np.full(n,np.nan)}
save('timing77_sensor.json',dict(index=samples.tolist(),phase=phase.tolist(),missing=bad.tolist()))
records=[];summary=[];pairs=[];hashes={};slope_stats=[]
for mode,arm in enumerate(p['arms'],1):
    file=here/f'timing77_a{mode}.bin';meta=ref.read_json(file.with_suffix('.json'))
    hashes[file.name]=hashlib.sha256(file.read_bytes()).hexdigest()
    assert meta['seed']==p['seed'] and meta['frames']==n and meta['arm']==mode
    assert abs(meta['k_lead']-cal['k_lead'])<1e-12
    np.testing.assert_allclose(meta['nodes'],nodes,rtol=0,atol=1e-12)
    grid=list(itertools.product(p['angles_deg'],p['polarity']))
    assert [(r['angle'],r['polarity']) for r in meta['rows']]==grid
    data=np.fromfile(file,dtype='<f8').reshape(len(grid),4,n)
    assert np.isfinite(data).all()
    for row,(az,s3,ph,lead) in zip(meta['rows'],data):
        assert row['valid']==n and not any(row['clips']),row
        angle=row['angle'];pol=row['polarity'];y=motion*pol
        a=ref.iir_dph2_filter(ph)
        # 逐帧独立复算驱动控制量，角度纹波仍用第76号的一阶滤波量。
        b=np.zeros(n)
        for j in range(1,n):
            b[j]=b[j-1]+(a[j]-b[j-1])/64
        out=a if mode==1 else 2*a-b
        err=float(np.max(np.abs(lead-cal['k_lead']*out)))
        assert err<1e-12
        freq=-out*hz*1000/(4*np.pi)
        if pol==0:
            # 双向斜坡中心的配对偏差。相位率还受模态频差影响，不能直接解释成绝对温度或群延迟。
            up=((t>=3)&(t<8))|((t>=24)&(t<29));down=(t>=10)&(t<22)
            z=freq-df
            slope_stats.append(dict(arm=arm,angle=angle,up_mean_mHz=float(z[up].mean()),
                down_mean_mHz=float(z[down].mean()),flat_std_mHz=float(freq[(t>=30.5)&(t<32)].std()),
                peak_abs_lead_urad=float(np.max(np.abs(lead))*1e6)))
        raw=common.body_angle(az,meta['B'])
        iq,sbar,valid=ref.iq_channel_linear(ref.basis_1d(az),s3,cal)
        x=ref.basis_2d_compact(az,ph)
        xa=ref.basis_ang_2phi(az,ph)
        rip=xa@cal['ang_ripple_2phi']+a*(xa@cal['ang_ripple_dph_2phi'])
        for name,ff in refs.items():
            est,weight,use=ref.fuse_fisher_linear(iq,sbar,valid,ff,cal,gate_mHz=1.2)
            held,ready=ref.guard(est)
            angle_c=ref.correct(x,raw,held,cal['bias_2d_compact'])-rip
            rates=common.window_rates(angle_c,hz)
            direction=common.decision(rates,meta['D'],np.array(meta['Z'])[:,0])[:,1]
            direction[~ready]=0
            seg=ref.score_segs(direction,rates,ready,pol,edges,y[edges[:-1]])
            post=t>=2;mv=(y!=0)&post;st=post&~mv
            # 拒发和允许发布但方向未定必须分列。静止轨迹与运动后的切换过渡单列。
            good=post&ready
            records.append(dict(arm=arm,reference=name,angle=angle,polarity=pol,lead_err=err,
                blocked=int(sum(~ready[post])),false_static=int(sum(direction[st]!=0)),
                reverse=int(sum(direction[mv]==-y[mv])),pending=int(sum((direction[mv]==0)&ready[mv])),
                motion_frames=int(sum(mv)),used_ref=int(sum(use[post])),segments=seg,
                mae_mHz=float(np.abs(held[good]-truth[good]).mean()) if good.any() else None,
                ready_sha256=hashlib.sha256(ready.astype('u1').tobytes()).hexdigest()))
    for name in refs:
        group=[r for r in records if r['arm']==arm and r['reference']==name]
        pure=[r for r in group if not r['polarity']];moving=[r for r in group if r['polarity']]
        bykey={(r['angle'],r['polarity']):r for r in group}
        paired=[]
        for ang,k in itertools.product(p['angles_deg'],(1,3,5)):
            xp,xm,x0=[bykey[ang,i]['segments'][k] for i in (1,-1,0)]
            gain=(xp['mean480']-xm['mean480'])/(.02*xp['target'])
            ok=not any(z['blocked'] for z in (xp,xm,x0))
            passed=ok and .9<=gain<=1.1 and xp['passed'] and xm['passed']
            paired.append(dict(arm=arm,reference=name,angle=ang,segment=k,valid=ok,passed=bool(passed),
                               gain=gain if ok else None,even_urad_s=500*(xp['mean480']+xm['mean480']) if ok else None))
        pairs.extend(paired)
        s=dict(arm=arm,reference=name,false=sum(r['false_static'] for r in pure),static_frames=len(pure)*(n-2*hz),
           blocked=sum(r['blocked'] for r in group),post_frames=len(group)*(n-2*hz),
           reverse=sum(r['reverse'] for r in moving),pending=sum(r['pending'] for r in moving),
           motion_frames=sum(r['motion_frames'] for r in moving),
           tail_reverse=sum(z['bad'] for r in moving for z in r['segments'] if z['target']),
           all7=sum(all(z['passed'] for z in r['segments']) for r in group),
           returns=[sum(r['segments'][k]['recovery'] for r in moving) for k in (2,4,6)],
           mirror_pass=sum(z['passed'] for z in paired),gain_pass=sum(z['valid'] and .9<=z['gain']<=1.1 for z in paired))
        print(s,flush=True);summary.append(s)
assert len(records)==72 and len(pairs)==72 and len(summary)==6
save('timing77_score.json',dict(summary=summary,diagnostic=slope_stats,sha256=hashes,pairs=pairs,records=records))
