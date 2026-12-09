"""第78号分层诊断，不回写观测器。只对相同物理条件的静止和正反轨迹进行配对。"""
from pathlib import Path
import json,itertools
import numpy as np

base=Path(__file__).resolve().parent
load=lambda f:json.loads((base/f).read_bytes())
p=load('timing78_protocol.json');s=load('timing78_score.json')
new=[r for r in s['records'] if r['seed']>0]
index={(r['method'],r['source'],r['seed'],r['profile'],r['angle'],r['polarity']):r for r in new}
assert len(index)==len(new)==1080
metrics=['passed','static_bad','blocked','reverse','pending','motion','returns','eligible_tail','below','risk','risk_hits','near_gate','near_misses']
def stats(g):
    r={k:sum(a[k] for a in g) for k in metrics}
    r['n']=len(g)
    r['mae_mHz']=float(np.mean([a['mae_mHz'] for a in g if a['mae_mHz'] is not None])) if any(a['mae_mHz'] is not None for a in g) else None
    r['longest']=max(a['longest'] for a in g)
    r['post_frames']=r['n']*17000
    r['static_frames']=sum(17000 for a in g if a['polarity']==0)
    # 风险标签使用固定的10 µrad/s标称余量，不拿实际方向反推权重。
    div=lambda x,y:x/y if y else None
    r['risk_precision']=div(r['risk_hits'],r['risk'])
    r['risk_recall']=div(r['risk_hits'],r['below'])
    r['nonrisk_below']=div(r['below']-r['risk_hits'],r['eligible_tail']-r['risk'])
    return r

tables=[];interactions=[]
for src,m in itertools.product(p['sources'],p['methods']):
    if src!='clean' and m=='oracle':continue
    pool=[a for a in new if a['method']==m and a['source']==src]
    assert len(pool)==120
    for key,vals in [('all',['all']),('angle',p['angles_deg']),('seed',[1,2]),('profile',p['profile'])]:
        for val in vals:
            g=[a for a in pool if key=='all' or a[key]==val]
            tables.append(dict(method=m,source=src,group=key,value=val,**stats(g)))
    q=tables[-(1+len(p['angles_deg'])+2+len(p['profile']))]
    print(src,m,'pass, false, reverse, pending, blocked, ret, risk, hits, low:',*[q[k] for k in
          ('passed','static_bad','reverse','pending','blocked','returns','risk','risk_hits','below')])
    if src!='clean':continue
    # 同向组形成完整2x2。反向组没有相应的负频差独变对照，不用它声称已识别交互项。
    for si,ang,k in itertools.product([1,2],p['angles_deg'],[1,3]):
        vals=[]
        for profile in p['profile'][:4]:
            z,plus,minus=[index[m,src,si,profile,ang,pol]['segments'][k] for pol in (0,1,-1)]
            assert not any(w['blocked'] for w in (z,plus,minus))
            vals.append([z['mean480']*1000,(plus['mean480']+minus['mean480'])*500,
                         (plus['mean480']-minus['mean480'])/(.02*plus['target'])])
        a,c,b,j=np.array(vals)
        interactions.append(dict(method=m,seed=si,angle=ang,segment=k,
          common_minus_flat=(c-a).tolist(),split_minus_flat=(b-a).tolist(),interaction=(j-c-b+a).tolist()))
    for term in ('common_minus_flat','split_minus_flat','interaction'):
        print(m,term,'peak',np.max(np.abs([r[term] for r in interactions if r['method']==m]),axis=0))

# 以未见角为单位核对盲测。无参考时两种方法必须逐帧完全相同。
for si,profile,ang,pol in itertools.product((1,2),p['profile'],p['angles_deg'],p['polarity']):
    a,b=[index[m,'absent',si,profile,ang,pol] for m in ('base','age')]
    assert a['decision_sha256']==b['decision_sha256']
assert len(interactions)==48
(base/'timing78_paired.json').write_text(json.dumps(dict(tables=tables,interaction_columns=['static_urad_s','even_urad_s','gain'],
      contrasts=interactions),indent=2,allow_nan=False)+'\n',encoding='utf-8',newline='\n')
