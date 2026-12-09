"""事后诊断：固定闭环原始轨迹，只切换读出端频差来源。真值禁止进入控制或正常发布。"""
import json,sys
from pathlib import Path
import numpy as np
here=Path(__file__).resolve().parent
base=Path(sys.argv[1]) if len(sys.argv)>1 else here.parent
prior=base/'prl_serial_soc_20261208'
sys.path[:0]=[str(prior),str(base/'dac_drive_trace_20261202')]
import check_timing76 as ref
import check_timing66 as common
from ref_trend77 import align_reference,unit_test
unit_test()

s=ref.read_json(here/'timing77_score.json')
p=ref.read_json(here/'timing77_protocol.json')
cal=ref.read_json(prior/'timing76_fit.json')
hz=1700
rows=[]
for trial in (76,77):
    # 76号用MATLAB的非负最近整数半点进位，单列与原Python ties-to-even 的差别。
    if trial==76:
        paths=[prior/'timing76_b2_dualramp']
        edges=np.array([0,4,10,14,20,24])*hz;target=np.array([0,1,0,-1,0])
    else:
        paths=[here/f'timing77_a{i}' for i in (1,2)]
        edges=np.array(p['motion_s'])*hz;target=np.sign(p['motion_mrad_s']).astype(int)
    for path in paths:
        meta=ref.read_json(path.with_suffix('.json'));n=meta['frames']
        raw=np.fromfile(path.with_suffix('.bin'),dtype='<f8').reshape(12,-1,n)
        t=np.arange(n)/hz
        if trial==76:
            node=np.clip(t-2,0,20)*2
            sp=np.array(meta['split_nodes_mHz'])
            truth=sp[np.floor(node+.5).astype(int)]
            tie_diff=int(np.count_nonzero(truth!=sp[np.rint(node).astype(int)]))
            seed=760200
        else:
            truth=np.array(meta['nodes'])[np.floor(t/p['node_period_s']+.5).astype(int),1]
            tie_diff=0;seed=770500
        ix,phase=ref.phase_sensor(truth,seed)
        fref=ref.from_reference(n,ix,phase)
        trend,cal_t=align_reference(n,ix,phase,fref,cal)
        for row,trace in zip(meta['rows'],raw):
            az,s3,ph=trace[:3];pol=row['polarity']
            iq,sbar,valid=ref.iq_channel_linear(ref.basis_1d(az),s3,cal)
            measured,_,_=ref.fuse_fisher_linear(iq,sbar,valid,fref,cal)
            aligned,_,_=ref.fuse_fisher_linear(iq,sbar,valid,trend,cal_t)
            a=ref.iir_dph2_filter(ph);xa=ref.basis_ang_2phi(az,ph)
            rip=xa@cal['ang_ripple_2phi']+a*(xa@cal['ang_ripple_dph_2phi'])
            for src,f in [('matched',measured),('oracle',truth),('trend',aligned)]:
                held,ready=ref.guard(f)
                corr=ref.correct(ref.basis_2d_compact(az,ph),common.body_angle(az,meta['B']),held,cal['bias_2d_compact'])-rip
                rates=common.window_rates(corr,hz)
                d=common.decision(rates,meta['D'],np.array(meta['Z'])[:,0])[:,1];d[~ready]=0
                seg=ref.score_segs(d,rates,ready,pol,edges,target*pol)
                if trial==77 and src=='matched':
                    old=next(z for z in s['records'] if z['arm']==p['arms'][meta['arm']-1] and
                        z['reference']=='normal' and z['angle']==row['angle'] and z['polarity']==pol)
                    assert old['segments']==seg
                # 分离幅值门与快慢窗一致性门。两门可同时不通过，计数不可相加。
                fail=[];below=[]
                for j,z in enumerate(seg):
                    sl=slice(edges[j+1]-hz,edges[j+1])
                    # 达标窗口仍可有少数帧处于幅度门下，不能把这些帧按零显示。
                    below.append(int(np.sum(abs(rates[sl,2])<=meta['Z'][1][0])))
                    if z['passed']:continue
                    fail.append(dict(segment=j,hits=z['correct'],bad=z['bad'],blocked=z['blocked'],
                        below_amp=below[-1],
                        inconsistent=int(np.sum(abs(rates[sl,0]-rates[sl,2])>meta['D'][1]))))
                rows.append(dict(dataset=path.name,source=src,angle=row['angle'],polarity=pol,
                       blocked=int(np.sum(~ready[2*hz:])),returns=sum(z.get('recovery',False) for z in seg[2::2]),
                       motion_reverse=sum(z['bad'] for z in seg if z['target']),
                       motion_mean=[z['mean480'] for z in seg[1::2]],
                       below_amp=below,ties_changed=tie_diff,mae_mHz=float(np.mean(abs(held[2*hz:]-truth[2*hz:]))),
                       static_bad=int(np.count_nonzero(d[2*hz:])) if not pol else None,fail=fail))
assert len(rows)==108
for dataset in sorted({r['dataset'] for r in rows}):
    for src in ('matched','oracle','trend'):
        group=[r for r in rows if r['dataset']==dataset and r['source']==src]
        print(dataset,src,group[0]['ties_changed'],sum(not r['fail'] for r in group),sum(r['static_bad'] or 0 for r in group),
              round(float(np.mean([r['mae_mHz'] for r in group if not r['polarity']])),5))
        if dataset.startswith('timing77'):
            print([(r['angle'],r['polarity'],r['fail']) for r in group if r['fail']])
(here/'timing77_diagnostic.json').write_text(json.dumps(rows,indent=2,allow_nan=False)+'\n',encoding='utf-8',newline='\n')
