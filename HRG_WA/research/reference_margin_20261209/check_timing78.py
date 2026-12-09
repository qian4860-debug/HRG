"""第78号交叉盲测。历史回放与新样本分开，故障从相位端点注入。"""
from pathlib import Path
import hashlib, itertools, json, sys
import numpy as np
from age78 import fuse,margin_proxy,test_age

here=Path(__file__).resolve().parent
base=Path(sys.argv[1]) if len(sys.argv)>1 and not sys.argv[1].startswith('--') else here.parent
p76=base/'prl_serial_soc_20261208';p77=base/'prl_route_20261208'
sys.path[:0]=[str(p76),str(base/'dac_drive_trace_20261202')]
import check_timing76 as ref
import check_timing66 as common
P=ref.read_json(here/'timing78_protocol.json')
C=ref.read_json(p76/'timing76_fit.json')
prior=ref.read_json(p77/'timing77_diagnostic.json')
HZ=P['hz']
hashes={};records=[];sensors=[];pairs=[]

def save(name,data):
    (here/name).write_text(json.dumps(data,separators=(',',':'),allow_nan=False)+'\n',encoding='utf-8',newline='\n')

def longest(v):
    edges=np.diff(np.r_[0,v.astype(int),0])
    return int((np.flatnonzero(edges<0)-np.flatnonzero(edges>0)).max(initial=0))

def inputs(path,si=0,cond=0):
    # 核查协议、行序、原始采样和闭环状态。频差真值只进入合成传感器和事后评分。
    meta=ref.read_json(path.with_suffix('.json'));n=meta['frames']
    binary=path.with_suffix('.bin')
    hashes[binary.name]=hashlib.sha256(binary.read_bytes()).hexdigest()
    x=np.fromfile(binary,dtype='<f8').reshape(len(meta['rows']),-1,n)
    assert len(x)==12 and np.isfinite(x).all()
    assert all(r['valid']==n and not any(r['clips']) for r in meta['rows'])
    t=np.arange(n)/HZ
    if path.name.startswith('timing76'):
        edges=np.array([0,4,10,14,20,24])*HZ;target=np.array([0,1,0,-1,0])
        truth=np.array(meta['split_nodes_mHz'])[np.floor(np.clip(t-2,0,20)*2+.5).astype(int)]
        seed=760200;profile='replay76'
    else:
        a=P if si else ref.read_json(p77/'timing77_protocol.json')
        edges=(np.array(a['motion_s'])*HZ).astype(int);target=np.sign(a['motion_mrad_s']).astype(int)
        if si:
            tt=np.arange(0,P['seconds']+.001,P['node_period_s'])
            knots=np.interp(tt,P['knot_s'],P['ramp_s'])
            grid=np.outer(knots,P['rates_mHz_s'][cond-1])+[0,50]
            np.testing.assert_allclose(meta['nodes'],grid,rtol=0,atol=1e-12)
            assert meta['seed']==P['seeds'][si-1] and n==P['seconds']*HZ
            assert meta['profile']==P['profile'][cond-1] and x.shape[1]==3
            assert [(r['angle'],r['polarity']) for r in meta['rows']]==list(itertools.product(P['angles_deg'],P['polarity']))
            profile=meta['profile'];seed=P['phase_seeds'][si-1]
        else:
            profile='replay77';seed=770500
        truth=np.array(meta['nodes'])[np.floor(t/a['node_period_s']+.5).astype(int),1]
    assert edges[-1]==n and abs(meta['k_lead']-C['k_lead'])<1e-12
    ix,phase=ref.phase_sensor(truth,seed)
    sensors.append(dict(dataset=path.name,index=ix.tolist(),phase=phase.tolist()))
    refs={}
    for src in P['sources'] if si else ['clean']:
        v=phase.copy()
        if src=='gap':v[(ix>=3*HZ)&(ix<5*HZ)]=np.nan
        if src=='jump':v[np.flatnonzero(ix>=3*HZ)[0]]+=.005
        refs[src]=np.full(n,np.nan) if src=='absent' else ref.from_reference(n,ix,v)
    return meta,x,profile,edges,target,truth,refs

def score(path,si=0,cond=0):
    meta,data,profile,edges,target,truth,refs=inputs(path,si,cond)
    N=len(truth);post=np.arange(N)>=2*HZ;Z=np.array(meta['Z'])[:,0];D=meta['D']
    for row,trace in zip(meta['rows'],data):
        az,s3,ph=trace[:3];pol=row['polarity'];angle=row['angle'];y=pol*target
        truth_dir=np.repeat(y,np.diff(edges));mv=truth_dir!=0
        tail=np.zeros(N,bool)
        for b,sign in zip(edges[1:],y):
            if sign:tail[b-HZ:b]=True
        raw=common.body_angle(az,meta['B']);X=ref.basis_2d_compact(az,ph)
        iq,slope,valid=ref.iq_channel_linear(ref.basis_1d(az),s3,C)
        xa=ref.basis_ang_2phi(az,ph)
        ripple=xa@C['ang_ripple_2phi']+ref.iir_dph2_filter(ph)*(xa@C['ang_ripple_dph_2phi'])
        for src,f in refs.items():
            for method in P['methods'] if src=='clean' else ('base','age'):
                if method=='oracle':
                    est=truth;sigma=np.zeros(N)
                else:
                    est,sigma,_=fuse(iq,slope,valid,f,C,method=='age')
                    if method=='base':
                        old=ref.fuse_fisher_linear(iq,slope,valid,f,C)[0]
                        np.testing.assert_allclose(est,old,rtol=0,atol=1e-11,equal_nan=True)
                held,ok=ref.guard(est)
                corr=ref.correct(X,raw,held,C['bias_2d_compact'])-ripple
                rates=common.window_rates(corr,HZ)
                d=common.decision(rates,D,Z)[:,1];d[~ok]=0
                seg=ref.score_segs(d,rates,ok,pol,edges,y)
                # 诊断不反馈。10 µrad/s 与幅值门之差是标称余量，按当前偏置导数投影到速率端。
                projected=margin_proxy(X,held,sigma,C['bias_2d_compact'])
                usable=tail&ok;weak=(np.abs(rates[:,2])<=Z[1])&usable
                at_risk=(projected>10-1000*Z[1])&usable
                distance=(abs(rates[:,2])-Z[1])*1000
                uncertain=(abs(distance)<=projected)&usable
                pending=(d==0)&mv&ok
                stats=dict(dataset=path.name,seed=si,profile=profile,angle=angle,polarity=pol,source=src,method=method,
                    passed=all(z['passed'] for z in seg),segments=seg,
                    static_bad=int(np.count_nonzero(d[post])) if not pol else 0,blocked=int(np.sum(post&~ok)),
                    reverse=int(np.sum(mv&(d==-truth_dir))),motion=int(mv.sum()),pending=int(pending.sum()),
                    longest=longest(pending),returns=sum(z.get('recovery',False) for z in seg[2::2]),
                    eligible_tail=int(usable.sum()),below=int(weak.sum()),risk=int(at_risk.sum()),risk_hits=int((at_risk&weak).sum()),
                    near_gate=int(uncertain.sum()),near_misses=int((uncertain&weak).sum()),
                    min_margin_urad_s=float(distance[usable].min()) if usable.any() else None,
                    mae_mHz=float(np.mean(abs(held[post&ok]-truth[post&ok]))) if np.any(post&ok) else None,
                    decision_sha256=hashlib.sha256((d+1+4*ok).astype('u1').tobytes()).hexdigest())
                if not si and method!='age':
                    z,=[a for a in prior if a['dataset']==path.name and a['source']==('matched' if method=='base' else 'oracle')
                        and a['angle']==angle and a['polarity']==pol]
                    assert stats['passed']==(not z['fail']) and stats['returns']==z['returns']
                    assert stats['static_bad']==(z['static_bad'] or 0) and abs(stats['mae_mHz']-z['mae_mHz'])<1e-10
                records.append(stats)
    print('checked',path.name,len(records),flush=True)

def group(rows):
    # 横向比较固定同一角、种子、故障和机械轨迹。反号配对始终使用同一噪声。
    agg=[]
    for profile,src,method in sorted({(r['profile'],r['source'],r['method']) for r in rows}):
        g=[r for r in rows if (r['profile'],r['source'],r['method'])==(profile,src,method)]
        assert len(g) in (12,24)
        key={(r['seed'],r['angle'],r['polarity']):r for r in g};assert len(key)==len(g)
        cur=[]
        for (si,angle,pol),row in key.items():
            if pol!=1:continue
            for k in range(1,len(row['segments']),2):
                a,b=[key[si,angle,q]['segments'][k] for q in (1,-1)]
                valid=not(a['blocked'] or b['blocked'])
                gain=(a['mean480']-b['mean480'])/(.02*a['target'])
                cur.append(dict(profile=profile,source=src,method=method,seed=si,angle=angle,segment=k,
                   gain=gain if valid else None,even=500*(a['mean480']+b['mean480']) if valid else None,
                   ok=bool(valid and .9<=gain<=1.1 and a['passed'] and b['passed'])))
        pairs.extend(cur)
        metrics=('passed','static_bad','blocked','reverse','motion','pending','returns','eligible_tail','below','risk','risk_hits','near_gate','near_misses')
        agg.append(dict(profile=profile,source=src,method=method,n=len(g),mirror=sum(x['ok'] for x in cur),
            npairs=len(cur),longest=max(z['longest'] for z in g),**{k:sum(z[k] for z in g) for k in metrics}))
    return agg

def paired_changes(rows):
    bykey={}
    for r in rows:
        key=(r['dataset'],r['angle'],r['polarity'],r['source'])
        bykey.setdefault(key,{})[r['method']]=r
    changes=[];blocked=False
    for key,d in bykey.items():
        a,b=d['base'],d['age']
        worse=[k for k in ('static_bad','reverse','blocked') if b[k]>a[k]]
        if a['passed'] and not b['passed']:worse.append('lost')
        if worse or a['passed']!=b['passed']:
            changes.append(dict(key=key,worse=worse,rescued=b['passed'] and not a['passed']))
        blocked |= bool(worse)
    return changes,blocked

if __name__=='__main__':
    test_age()
    score(p76/'timing76_b2_dualramp');score(p77/'timing77_a1')
    replay_only='--replay' in sys.argv
    if not replay_only:
        for si,cond in itertools.product((1,2),range(1,6)):
            score(here/f'timing78_s{si}_p{cond}',si,cond)
    summary=group(records);changes,blocked=paired_changes(records)
    assert len(records)==(72 if replay_only else 1152)
    diffs=[]
    for new in (False,True):
        counts=[sum(r['passed'] for r in records if bool(r['seed'])==new and r['method']==m and r['source']=='clean') for m in ('base','age')]
        diffs.append(counts[1]-counts[0])
    for s in summary:
        if s['source']=='clean':print(s['profile'],s['method'],*[s[k] for k in ('passed','static_bad','reverse','pending','returns','mirror')])
    if not replay_only:
        assert len(summary)==51 and len({r['dataset'] for r in records})==12
        save('timing78_sensor.json',sensors)
        save('timing78_score.json',dict(sha256=hashes,delta=diffs,promote=not blocked and min(diffs)>0,
                                        changes=changes,summary=summary,pairs=pairs,records=records))
