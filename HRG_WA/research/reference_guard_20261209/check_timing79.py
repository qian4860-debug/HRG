"""第79号。只用真实可用的区间差分做隔离，运动真值只供末端评分。"""
from pathlib import Path
import hashlib, json, itertools, sys
import numpy as np
from guard79 import isolate, unit_tests

HERE = Path(__file__).resolve().parent
ROOT = Path(sys.argv[1]) if len(sys.argv)>1 else HERE.parent
OLD = ROOT/'reference_margin_20261209'
sys.path.insert(0,str(OLD))
import check_timing78 as prev
from check_timing78 import ref, common, C, HZ

P = ref.read_json(HERE/'timing79_protocol.json')
old = ref.read_json(OLD/'timing78_score.json')
baseline = {(r['dataset'],r['angle'],r['polarity'],r['source']):r['decision_sha256']
            for r in old['records'] if r['method']=='base'}
records, sensors, cases, pairs = [], [], [], []
hashes = {}


def save(name, obj):
    (HERE/f'timing79_{name}.json').write_text(json.dumps(obj,allow_nan=False,separators=(',',':'))+'\n',
                                            encoding='utf-8',newline='\n')


def inputs(path, i, j):
    # 历史的半节点取整、布局和传感器种子复用第78号核验入口，逐文件核对哈希。
    if not path.name.startswith('timing79'):
        meta,x,profile,edges,y,_,_ = prev.inputs(path,i,j)
        s = prev.sensors[-1]
        ix,phase = np.array(s['index']),np.array(s['phase'])
        sha = prev.hashes[path.name+'.bin']
        assert sha == old['sha256'][path.name+'.bin']
        group = 'dev' if i else 'history'
    else:
        meta = ref.read_json(path.with_suffix('.json'))
        n = meta['frames']
        raw = path.with_suffix('.bin').read_bytes()
        sha = hashlib.sha256(raw).hexdigest()
        x = np.frombuffer(raw,dtype='<f8').reshape(12,3,n)
        assert n==20400 and np.isfinite(x).all() and P['seeds'][i-1]==meta['seed']
        assert all(r['valid']==n and not any(r['clips']) for r in meta['rows'])
        assert [(r['angle'],r['polarity']) for r in meta['rows']]==list(itertools.product(P['angles_deg'],P['polarity']))
        assert meta['profile']==P['profile'][j-1] and abs(meta['k_lead']-C['k_lead'])<1e-12
        grid = np.interp(np.arange(49)/4,P['knot_s'],P['ramp_s'])
        nodes = np.outer(grid,P['rates_mHz_s'][j-1])+[0,50]
        np.testing.assert_allclose(meta['nodes'],nodes,atol=1e-12,rtol=0)
        phys = nodes[np.floor(np.arange(n)/425+.5).astype(int),1]
        ix,phase = ref.phase_sensor(phys,P['phase_seeds'][i-1])
        edges = (np.array(P['motion_s'])*HZ).astype(int)
        y = np.sign(P['motion_mrad_s']).astype(int)
        group = 'new'
    hashes[path.name] = sha
    sensors.append(dict(dataset=path.name,index=ix.tolist(),phase=phase.tolist()))
    return meta,x,group,edges,y,ix,phase


def faults(n,ix,phase,group):
    # 注入到端点再作差。gap_spike 发生在缺点后的首个可形成完整差分的右端点。
    specs = [('clean',0,0)]
    if group=='dev':
        specs += [('absent',0,0),('gap',0,0),('spike',5,3)]
    if group=='new':
        specs += [('absent',0,0),('gap',0,0),('gap_spike',5,5.25)]
        specs += [(kind,sign*level,t) for kind,level,sign,t in
                  itertools.product(P['profiles'],P['levels_mrad'],[1,-1],P['event_s'])]
    for kind,amp,t in specs:
        v = phase.copy()
        if kind=='absent':
            v[:] = np.nan
        if kind.startswith('gap'):
            v[(ix>=3*HZ)&(ix<5*HZ)] = np.nan
        k = int(np.searchsorted(ix,t*HZ))
        if amp:
            v[k:(k+1 if kind!='step' else None)] += amp/1000
        f = ref.from_reference(n,ix,v) if kind!='absent' else np.full(n,np.nan)
        cases.append(dict(sensor=len(sensors),kind=kind,amp=amp,event=int(ix[k]) if amp else -1))
        yield len(cases),f


def compare(d,ok,alarm,clean,mv,actual,static,k):
    # 逐帧与同算法正常参考比较。先统计完整时段的代价，另外截取异常后2秒。
    d0,ok0 = clean
    wrong = lambda v: ((v!=0)&static) | (mv&(v==-actual))
    excess = wrong(d)&~wrong(d0)
    lost = mv&(d0==actual)&(d!=actual)
    post = np.arange(len(d))>=3400
    out = dict(extra=int(excess[post].sum()),lost=int(lost.sum()),blocked=int((post&~ok).sum()),
               static_bad=int(((d!=0)&post&static).sum()),reverse=int((mv&(d==-actual)).sum()),
               pending=int((mv&ok&(d==0)).sum()),correct=int((mv&(d==actual)).sum()),
               longest=prev.longest(post&~ok),alarm=int((alarm&post).sum()))
    if k<0:
        return out
    end = k+3400
    assert end<=len(d)
    q = slice(k,end)
    hit = np.flatnonzero(alarm[q])
    bad = np.flatnonzero(excess[q])
    blocked = np.flatnonzero(~ok[q])
    # 取最后一个不可用帧后连续200帧确认。区间内全可用记0，观察到末尾仍不足200帧记删失。
    finish = int(blocked[-1])+201 if len(blocked) else 0
    out.update(added2=int(len(bad)),invalid2=int(len(blocked)),lost2=int(lost[q].sum()),
               first_alarm=int(hit[0]) if len(hit) else -1,first_bad=int(bad[0]) if len(bad) else -1,
               recovery=finish if finish<=3400 else -1)
    return out


def evaluate(path,i=0,j=0):
    meta,data,group,edges,y,ix,phase = inputs(path,i,j)
    n = meta['frames']
    for cid,f in faults(n,ix,phase,group):
        spec = cases[cid-1]
        event = spec['event']
        for mode in P['methods']:
            use,alarm,delta,confirmed = isolate(f,mode)
            tail = []
            for row,(info,tr) in enumerate(zip(meta['rows'],data),1):
                pol,ang = info['polarity'],info['angle']
                key = (row,mode)
                if spec['kind']=='clean' and mode=='base':
                    az,s3,ph = tr[:3]
                    x = ref.basis_2d_compact(az,ph)
                    iq = ref.iq_channel_linear(ref.basis_1d(az),s3,C)
                    xa = ref.basis_ang_2phi(az,ph)
                    ripple = xa@C['ang_ripple_2phi']+ref.iir_dph2_filter(ph)*(xa@C['ang_ripple_dph_2phi'])
                    cache[row] = x,iq,ripple,common.body_angle(az,meta['B'])
                x,iq,ripple,raw = cache[row]
                held,ok = ref.guard(ref.fuse_fisher_linear(*iq,use,C)[0])
                corr = ref.correct(x,raw,held,C['bias_2d_compact'])-ripple
                rates = common.window_rates(corr,HZ)
                d = common.decision(rates,meta['D'],np.asarray(meta['Z'])[:,0])[:,1]
                d[~ok] = 0
                digest = hashlib.sha256((d+1+4*ok+8*alarm+16*confirmed).astype('u1').tobytes()).hexdigest()
                source = 'jump' if spec['kind']=='spike' else spec['kind']
                rawhash = hashlib.sha256((d+1+4*ok).astype('u1').tobytes()).hexdigest()
                if mode=='base' and group!='new':
                    assert rawhash==baseline[path.name,ang,pol,source]
                if spec['kind']=='clean':
                    clean[key] = d,ok
                labels = y*pol
                actual = np.repeat(labels,np.diff(edges))
                seg = ref.score_segs(d,rates,ok,pol,edges,labels)
                tail.append(seg)
                r = compare(d,ok,alarm,clean[key],actual!=0,actual,pol==0,event)
                r.update(case=cid,row=row,group=group,mode=mode,angle=ang,pol=pol,passed=all(z['passed'] for z in seg),
                         returns=sum(z.get('recovery',False) for z in seg[2::2]),sha=digest,
                         unchanged=bool(np.array_equal(d,clean[row,'base'][0]) and np.array_equal(ok,clean[row,'base'][1])))
                records.append(r)
            # 以静止、正、反顺序配对。每个运动段保留归一奇项增益和双侧判决成功标记。
            for p in range(0,12,3):
                for k in range(1,len(y),2):
                    a,b = tail[p+1][k],tail[p+2][k]
                    gain = (a['mean480']-b['mean480'])/(.02*a['target'])
                    good = a['passed'] and b['passed'] and .9<=gain<=1.1
                    pairs.append(dict(case=cid,mode=mode,row=p+1,seg=k,ok=bool(good),
                                      gain=gain if not (a['blocked'] or b['blocked']) else None))
    print(path.name,len(records),flush=True)


if __name__=='__main__':
    unit_tests()
    cache,clean = {},{}
    evaluate(prev.p76/'timing76_b2_dualramp')
    evaluate(prev.p77/'timing77_a1')
    for i,j in itertools.product((1,2),range(1,6)):
        evaluate(OLD/f'timing78_s{i}_p{j}',i,j)
    for i,j in itertools.product((1,2),(1,2)):
        evaluate(HERE/f'timing79_s{i}_p{j}',i,j)
    assert len(records)==5544 and len(cases)==154
    save('cases',dict(protocol=P,sensors=sensors,cases=cases))
    save('digests',[r.pop('sha') for r in records])
    save('score',dict(sha256=hashes,records=records,pairs=pairs))
