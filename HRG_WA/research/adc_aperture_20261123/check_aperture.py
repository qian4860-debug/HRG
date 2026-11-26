"""按冻结的启动/后段口径核对两路采样时差的逐轨回执。"""
import argparse
import json
import math
from pathlib import Path


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def check(folder, project):
    """先复现无偏移基线，再分别核验方向、成对增益、绝对误差、有效覆盖。"""
    data = read(folder/"aperture_results.json")
    rates = (-1, -.3, 0, .3, 1)
    offsets = ((0,0), (1,0), (0,1), (4,0), (0,4), (4,4))
    cases = data["cases"]
    ix = {(r["bits"],r["beta_deg"],tuple(r["offset_eighths"]),r["speed_mrad_s"]):r for r in cases}
    assert len(ix)==len(cases)==120
    oracle=read(folder/"aperture_oracle.json")
    assert len(oracle)==len(data["check_traces"])==2
    checks=[]
    for direct,fast in zip(oracle,data["check_traces"]):
        for field in ["bits","beta_deg","speed_mrad_s","offset_eighths","frame_times_s",
                      "valid_samples","valid_codes_sum","valid_codes_sum_sq"]:
            assert direct[field]==fast[field],field
        bounds={}
        for key,tol in [("azimuth4_rad",1e-8),("body_rad",1e-8),("corrected_error_mrad_s",1e-7)]:
            assert len(direct[key])==len(fast[key])
            bounds[key]=max(abs(a-b) for a,b in zip(direct[key],fast[key]))
            assert bounds[key]<tol,(key,bounds[key])
        checks.append(dict(bits=direct["bits"],offset_eighths=direct["offset_eighths"],max_differences=bounds))
    profiles=[]
    for bits in (12,16):
        for beta in (28.125,61.875):
            for offset in offsets:
                rows = {r:ix[bits,beta,offset,r] for r in rates}
                for r in rows.values():
                    assert r["sample_composition_delta"]<1e-12
                    assert all(math.isclose(n,i*1e9/(8*data["fs_Hz"])) for n,i in zip(r["offset_ns"], offset))
                    for w,e in enumerate(r["errors_mrad_s"]):
                        assert r["passed"][w] == (e is not None and abs(e)<=.25)
                windows=[]
                for w in (0,1):
                    pairs=[]
                    for v in (.3,1):
                        a,b=(rows[s]["errors_mrad_s"][w] for s in (v,-v))
                        gain=1+(a-b)/(2*v) if a is not None and b is not None else None
                        signs=gain is not None and a+v>0 and b-v<0
                        good=signs and abs(gain-1)<=.05 and rows[v]["passed"][w] and rows[-v]["passed"][w]
                        pairs.append(dict(amplitude_mrad_s=v,gain=gain,directions=signs,passed=good))
                    windows.append(dict(single_pass=sum(r["passed"][w] for r in rows.values()),
                                        pair_pass=sum(p["passed"] for p in pairs),pairs=pairs))
                profiles.append(dict(bits=bits,beta_deg=beta,offset_eighths=list(offset),
                                     min_headroom_V=min(r["min_connected_headroom_V"] for r in rows.values()),
                                     adc_clips=sum(r["adc_clipped_samples"] for r in rows.values()),
                                     dac_clips=sum(r["dac_clipped_samples"] for r in rows.values()),
                                     duty=sum(r["valid_frames"] for r in rows.values())/sum(r["frames"] for r in rows.values()),
                                     windows=windows))
    # 对接上一轮的同初角、同速率、同增益及量程回执，后窗和启动窗均须核对。
    baseline=[]
    for bits,n in ((12,9),(16,8)):
        prev=read(project/f"research/adc_gain_range_20261120/profile_{n:02}.json")
        assert prev["adc_bits"]==bits and prev["beta_deg"]==28.125
        errs=[]
        for r in prev["cases"]:
            actual=ix[bits,28.125,(0,0),r["rate_mrad_s"]]["errors_mrad_s"]
            errs.extend(abs(a-b) for a,b in zip(actual,r["corrected_error_mrad_s"]))
        assert max(errs)<1e-7, (bits,max(errs))
        baseline.append(dict(bits=bits,trajectories=5,max_error_delta_mrad_s=max(errs)))
    return dict(scope=data["scope"],window_seconds=data["windows_s"],baseline=baseline,oracle_checks=checks,profiles=profiles)


if __name__=="__main__":
    here=Path(__file__).resolve().parent
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--folder",type=Path,default=here)
    cli.add_argument("--project",type=Path,default=here.parents[1])
    args=cli.parse_args()
    report=check(args.folder,args.project)
    (args.folder/"aperture_scoreboard.json").write_text(
        json.dumps(report,indent=2,allow_nan=False)+"\n", encoding="utf-8",newline="\n")
    for p in report["profiles"]:
        late=p["windows"][1]
        print(p["bits"],p["beta_deg"],p["offset_eighths"],late["single_pass"],late["pair_pass"])
