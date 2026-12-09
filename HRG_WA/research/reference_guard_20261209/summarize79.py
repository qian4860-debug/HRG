"""按故障、幅度、时刻和角度成对统计，禁止将未发布帧当成正确判决。"""
from pathlib import Path
import json

root=Path(__file__).resolve().parent
def read(name):
    return json.loads((root/f'timing79_{name}.json').read_bytes())

s=read('score')
cases=read('cases')['cases']
rows=s['records']
index={(r['case'],r['row'],r['mode']):r for r in rows}
assert len(index)==len(rows)==5544
for r in rows:
    r.update(cases[r['case']-1])
    # 每条物理轨迹有唯一完整参考，后续事件配对时不能换角、换种子或换运动极性。
    if r['kind']=='clean':
        assert r['alarm']==0 and r['unchanged']
    if r['group']!='history':
        assert r['correct']+r['pending']+r['reverse']<=9350*abs(r['pol'])

def summary(group,tag,mode,z):
    totals=('passed','static_bad','reverse','extra','lost','blocked','correct','pending','returns','alarm')
    r={k:sum(a[k] for a in z) for k in totals}
    r.update(group=group,tag=tag,mode=mode,n=len(z),max_block=max(a['longest'] for a in z))
    mv=sum(abs(a['pol']) for a in z)
    ids={a['case'] for a in z}
    pairs=[a for a in s['pairs'] if a['case'] in ids and a['mode']==mode and (a['case'],a['row']) in
           rowids]
    r.update(mirror=sum(x['ok'] for x in pairs),npairs=len(pairs))
    if group!='history':
        r.update(moving=9350*mv,static=17000*(len(z)-mv),post=17000*len(z),
                 moving_blocked=9350*mv-r['correct']-r['pending']-r['reverse'])
    if z[0]['event']>=0:
        # 首次防错按原方案确实发生新增错误的轨迹计，确认延迟不能回填。
        assert all(a['event']>=0 for a in z)
        affected=[a for a in z if index[a['case'],a['row'],'base']['first_bad']>=0]
        early=[a for a in affected if 0<=a['first_alarm']<=index[a['case'],a['row'],'base']['first_bad']]
        recovery=[a['recovery'] for a in z]
        r.update(added2=sum(a['added2'] for a in z),lost2=sum(a['lost2'] for a in z),
                 invalid2=sum(a['invalid2'] for a in z),alarm_trials=sum(a['first_alarm']>=0 for a in z),
                 affected=len(affected),early=len(early),prevented=sum(a['added2']==0 for a in affected),
                 residual=sum(a['added2']>0 for a in z),no_alarm_bad=sum(a['first_alarm']<0 and a['added2']>0 for a in z),
                 before_alarm=sum(0<=a['first_bad']<a['first_alarm'] for a in z),
                 censored=recovery.count(-1),worst_confirm=max(recovery),late=sum(v<0 or v>2550 for v in recovery))
    return r

tables=[]
for group in ('history','dev','new'):
    for mode in ('base','immediate','confirm'):
        pool=[a for a in rows if a['mode']==mode and a['group']==group]
        groups={k:[a for a in pool if a['kind']==k] for k in sorted({a['kind'] for a in pool})}
        if group=='new':
            faults=[a for a in pool if a['kind'] in ('spike','step')]
            groups['faults']=faults
            for field in ('angle','amp','event','sensor'):
                for value in sorted({a[field] for a in faults}):
                    groups[f'{field}_{value}']=[a for a in faults if a[field]==value]
            for level in (.6,1.2,5):
                groups[f'level_{level}']=[a for a in faults if abs(a['amp'])==level]
        for tag,z in groups.items():
            rowids={(a['case'],a['row']) for a in z}
            tables.append(summary(group,tag,mode,z))

def result(group,tag,mode):
    return next(a for a in tables if (a['group'],a['tag'],a['mode'])==(group,tag,mode))

# 验证开发回放与第78号一致，且每种策略均保留同样的正常方向和有效状态。
prior=result('dev','spike','base')
assert (prior['static_bad'],prior['reverse'],prior['passed'])==(11965,5687,84)
decisions={}
for mode in ('immediate','confirm'):
    tests=[a for a in tables if a['mode']==mode and a['tag'] in ('spike','step','gap_spike')]
    decisions[mode]=all(a['extra']==0 and a['late']==0 for a in tests)
    print(mode,decisions[mode],result('new','faults',mode))
out=dict(promote=decisions,tables=tables)
(root/'timing79_summary.json').write_text(json.dumps(out,ensure_ascii=False,indent=2,allow_nan=False)+'\n',
                                          encoding='utf-8',newline='\n')
