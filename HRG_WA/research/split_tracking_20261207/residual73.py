"""第73号事后诊断。只比较相同时间段，独立静止轨迹不参与方向判断或标定。"""
import json
from pathlib import Path
import numpy as np

base=Path(__file__).resolve().parent
score=json.loads((base/"timing73_score.json").read_text(encoding="utf-8"))
rows={(r["block"],r["angle"],r["method"],r["split"],r["polarity"]):r for r in score["records"]}
assert len(rows)==810
output=[]
for (block,angle,method,freq,pol),static in rows.items():
    if pol!=0:
        continue
    def at(f,p,k):
        return rows[block,angle,method,f,p]["segments"][k]
    # 第二段运动末秒，正序输入为负。将零输入、同种子镜像半和、无阶跃基线全部保留。
    z=at(freq,0,3)
    plus=at(freq,-1,3)
    minus=at(freq,1,3)
    before=at(50,0,3)
    end=at(freq,0,4)
    eligible=not any(w["blocked"] for w in (z,plus,minus,before,end))
    row=dict(block=block,panel=static["panel"],angle=angle,method=method,split=freq,eligible=eligible)
    if eligible:
        for name in ("mean80","mean480"):
            scale=1000
            even=(plus[name]+minus[name])*scale/2
            row[name]=dict(static_urad_s=z[name]*scale,even_urad_s=even,
                even_minus_static_urad_s=even-z[name]*scale,
                static_minus_50_urad_s=(z[name]-before[name])*scale,
                final_static_urad_s=end[name]*scale)
        row.update(wrong=plus["bad"]+minus["bad"],max_pending_frames=max(plus["longest_pending"],minus["longest_pending"]),
                   final_static_bad=end["bad"],returns=[sum(at(freq,p,k)["recovery"] for p in (-1,1)) for k in (2,4)])
    output.append(row)
assert len(output)==270 and sum(not r["eligible"] for r in output)==3
for method in ("new50","iq","oracle"):
    for f in (45,50,55):
        group=[r for r in output if r["eligible"] and r["method"]==method and r["split"]==f and r["panel"] in (1,3)]
        assert len(group)==16
        print(method,f,"peak |even-static|, |static-50|, |static| (urad/s), wrong, max pending",
              *(round(max(abs(r["mean480"][v]) for r in group),5) for v in
                 ("even_minus_static_urad_s","static_minus_50_urad_s","static_urad_s")),
              sum(r["wrong"] for r in group),max(r["max_pending_frames"] for r in group))
(base/"timing73_residual.json").write_text(json.dumps(output,allow_nan=False,separators=(",",":"))+"\n",encoding="utf-8",newline="\n")
