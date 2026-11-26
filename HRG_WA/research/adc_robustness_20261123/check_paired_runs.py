"""用原始低速斜率独立重算正负成对验收，区分共用和不同起始种子。"""
from collections import defaultdict
import argparse
import json
import math
from pathlib import Path


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def assess_pair(pos, neg, amplitude, window):
    # 先检查速率的可用性。拒发保留在计划分母，不能对残存点取平均后放行。
    for row in (pos, neg):
        if row["frames"] != row["valid_frames"] or row["adc_clip_ticks"] or row["dac_clip_ticks"]:
            return None
    p, n = (r["corrected_rate_mrad_s"][window] for r in (pos,neg))
    assert all(math.isfinite(x) for x in (p,n))
    gain=(p-n)/(2*amplitude)
    sign = n<0<p
    absolute = max(abs(p-amplitude),abs(n+amplitude))<=.25
    return gain, sign, absolute, sign and absolute and abs(gain-1)<=.05


def analyze(receipt):
    rows=receipt["rows"]
    groups=defaultdict(dict)
    for row in rows:
        group=groups[row["bits"],row["beta_deg"],row["arm"]]
        key=row["rep"],row["truth_mrad_s"]
        assert key not in group
        group[key]=row
    assert len(rows)==200 and len(groups)==16
    out=[]
    for (bits,beta,arm),cases in sorted(groups.items()):
        reps=[0] if arm=="clean" else [1,2,3]
        assert set(cases)=={(i,v) for i in reps for v in [-1,-.3,0,.3,1]}
        for w in (0,1):
            for amp in (.3,1.):
                for shared in ([True] if arm=="clean" else [True,False]):
                    idx=[(a,b) for a in reps for b in reps if (a==b)==shared]
                    vals=[assess_pair(cases[a,amp],cases[b,-amp],amp,w) for a,b in idx]
                    kept=[v for v in vals if v is not None]
                    gains=[v[0] for v in kept]
                    out.append(dict(bits=bits,beta_deg=beta,arm=arm,window=w,amplitude_mrad_s=amp,
                        pairing="shared" if shared else "cross",planned=len(idx),scored=len(kept),
                        direction_pass=sum(v[1] for v in kept),both_absolute_pass=sum(v[2] for v in kept),
                        pair_pass=sum(v[3] for v in kept),gain_min=min(gains,default=None),gain_max=max(gains,default=None)))
    return dict(scope="same initial angle and arm; cross pairs reuse three generated noise streams; no new physical trials",rows=out)


if __name__=="__main__":
    root=Path(__file__).resolve().parent
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--folder",type=Path,default=root)
    args=cli.parse_args()
    receipt=analyze(load(args.folder/"adc_noise_dither.json"))
    (args.folder/"paired_seed_checks.json").write_text(json.dumps(receipt,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
