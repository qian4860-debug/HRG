"""逐帧重算角速率、验收各拟合窗并核对原生 Simulink 与第 56 号回放。"""
import argparse
import json
import math
from itertools import product
from pathlib import Path


WINDOWS = ((.02, .06), (.16, .24), (.16, .40), (.32, .40))
RATES = (-.3, 0., .3)
ARMS = ("clean", "noise", "dither", "both")
OFFSETS = ((0, 0), (0, 8))
ABS_LIMIT = .25
GAIN_LIMIT = .05


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def fit_windows(time, angle):
    """半开窗最小二乘。先对两轴去均值，角单位 rad，输出 mrad/s。"""
    assert len(time) == len(angle) and all(math.isfinite(a) for a in angle)
    assert time[0] == 0 and all(a < b for a, b in zip(time,time[1:]))
    slopes, counts = [], []
    for lo, hi in WINDOWS:
        points = [(t,a) for t,a in zip(time,angle) if lo <= t < hi]
        n = len(points)
        assert n >= 2
        mt = math.fsum(p[0] for p in points) / n
        ma = math.fsum(p[1] for p in points) / n
        slopes.append(1000 * math.fsum((t-mt)*(a-ma) for t,a in points) /
                      math.fsum((t-mt)**2 for t,_ in points))
        counts.append(n)
    return slopes, counts


def assess(values):
    """全部设计工况保留在分母；零速、方向、双侧绝对误差和增益逐项独立给分。"""
    n,z,p = values
    zero = z is not None and abs(z) <= ABS_LIMIT
    available = n is not None and p is not None
    gain = (p-n)/.6 if available else None
    sign = available and n < 0 < p
    absolute = available and max(abs(n+.3),abs(p-.3)) <= ABS_LIMIT
    gain_ok = available and abs(gain-1) <= GAIN_LIMIT
    pair = sign and absolute and gain_ok
    return dict(rates_mrad_s=values, gain=gain, midpoint_mrad_s=(p+n)/2 if available else None,
                directions=sign, zero=zero, both_absolute=absolute, gain_pass=gain_ok,
                pair=pair, all_three=pair and zero)


def checked_rates(r, t):
    """只对整轨有效、无 ADC/DAC 削顶的结果验收，并对照 MATLAB 给出的斜率。"""
    assert r["frames"] == len(t) and 0 <= r["valid_frames"] <= r["frames"]
    assert min(r["adc_clip_ticks"],r["dac_clip_ticks"]) >= 0
    if r["valid_frames"] != len(t) or r["adc_clip_ticks"] or r["dac_clip_ticks"]:
        assert all(v is None for v in r["rate_mrad_s"])
        return [None]*len(WINDOWS), 0
    slopes, counts = fit_windows(t,r["angle_rad"])
    assert counts == r.get("window_frames",r.get("frames_in_window"))
    assert len(r["rate_mrad_s"]) == len(r["error_mrad_s"]) == len(WINDOWS)
    max_err = max(abs(a-b) for a,b in zip(slopes,r["rate_mrad_s"]))
    assert max_err < 1e-8, ("角度回算速率不符",max_err)
    assert all(abs(a-r["truth_mrad_s"]-b)<1e-8 for a,b in zip(slopes,r["error_mrad_s"]))
    return slopes, max_err


def sweep_scores(data):
    assert tuple(map(tuple,data["windows_s"])) == WINDOWS
    assert (data["sample_rate_Hz"],data["duration_s"],data["beta_deg"]) == (5440000,.48,39.375)
    assert (data["noise_input_rms_V"],data["dither_rms_LSB"]) == (1e-5,.5)
    rows, fits, seeds, refs = {}, {}, {}, {}
    max_fit_err = 0
    for r in data["rows"]:
        g, off, v, arm = r["seed_group"], tuple(r["offset_16"]), r["truth_mrad_s"], r["arm"]
        key = g, off, v, arm
        assert key not in rows and r["bits"] == 16 and r["beta_deg"] == 39.375
        assert r["ref_ok"] and refs.setdefault(off,r["ref_delay_s"]) == r["ref_delay_s"]
        assert seeds.setdefault((g,v),[r["noise_seed"],*r["dither_seeds"]]) == [r["noise_seed"],*r["dither_seeds"]]
        assert math.isclose(r["adc_pin_noise_rms_V"],80e-6 if arm in ("noise","both") else 0.)
        assert r["dither_rms_LSB"] == (.5 if arm in ("dither","both") else 0)
        assert r["frames"] == 816
        rows[key] = r
        fits[key], err = checked_rates(r,data["frame_time_s"])
        max_fit_err = max(max_fit_err,err)
    assert set(rows) == set(product((1,2,3),OFFSETS,RATES,ARMS))
    # 三种输入的噪声/两路抖动种子均为预先固定；防止种子碰撞伪造留出组。
    assert all(len(set(channel)) == len(seeds) for channel in zip(*seeds.values()))
    for g,off,v in product((2,3),OFFSETS,RATES):
        # 无扰动组的实际输入恒定。额外两组重复用于检验，不能当成独立重复。
        assert fits[1,off,v,"clean"] == fits[g,off,v,"clean"]
    groups, effects, summaries = [], [], []
    for g, off, w in product((1,2,3), OFFSETS, range(len(WINDOWS))):
        gains = {}
        for arm in ARMS:
            result = assess([fits[g,off,r,arm][w] for r in RATES])
            groups.append(dict(seed_group=g,offset_16=off,window_s=WINDOWS[w],arm=arm,**result))
            gains[arm] = result["gain"]
        # 因素差以无量纲成对增益表示。交互差为剩余的双因素项，不解释为来源方差。
        n = d = cross = None
        if all(x is not None for x in gains.values()):
            n = gains["noise"]-gains["clean"]
            d = gains["dither"]-gains["clean"]
            cross = gains["both"]-gains["noise"]-gains["dither"]+gains["clean"]
        effects.append(dict(seed_group=g,offset_16=off,window_s=WINDOWS[w],
                            noise_minus_clean=n,dither_minus_clean=d,interaction=cross))
    for cohort, offset, w, arm in product(("replay","new"),OFFSETS,WINDOWS,ARMS):
        selected = [r for r in groups if (r["seed_group"]==1)==(cohort=="replay")
                    and (r["offset_16"],r["window_s"],r["arm"])==(offset,w,arm)]
        summaries.append(dict(cohort=cohort,offset_16=offset,window_s=w,arm=arm,planned=len(selected),
                              **{k:sum(r[k] for r in selected) for k in
                                 ("directions","zero","both_absolute","gain_pass","pair","all_three")}))
    result=dict(trajectories=len(rows),frames=sum(r["frames"] for r in rows.values()),
                valid_frames=sum(r["valid_frames"] for r in rows.values()),
                adc_clip_ticks=sum(r["adc_clip_ticks"] for r in rows.values()),
                dac_clip_ticks=sum(r["dac_clip_ticks"] for r in rows.values()),
                max_rate_refit_delta_mrad_s=max_fit_err,pairs=groups,summary=summaries,
                paired_gain_effects=effects)
    return rows, fits, result


def replay_check(old, rows, fits):
    """与 240 ms 独立原结果匹配全部六条前缀、两个原窗和噪声种子。"""
    matched, differences = [], []
    for prior in old["rows"]:
        if prior["bits"]!=16 or prior["permutation"]!=3 or not prior["calibrated"]:
            continue
        off, v = tuple(prior["offset_16"]), prior["truth_mrad_s"]
        key = 1, off, v, "both"
        row=rows[key]
        for field in ("bits","beta_deg","ref_delay_s","noise_seed","dither_seeds"):
            assert row[field]==prior[field],field
        assert all(v is not None for v in fits[key][:2]), "原本有效的第56号回放发生拒发"
        delta=[current-reference for current,reference in zip(fits[key][:2],prior["rate_mrad_s"])]
        differences.extend(map(abs,delta))
        matched.append(dict(offset_16=off,truth_mrad_s=v,delta_mrad_s=delta))
    assert {(m["offset_16"],m["truth_mrad_s"]) for m in matched}==set(product(OFFSETS,RATES))
    assert max(differences)<1e-7, ("第56号前缀偏差",max(differences))
    return dict(matched=len(matched),max_rate_delta_mrad_s=max(differences),rows=matched)


def native_check(native, rows, fits):
    """原生实际各帧先拟合斜率，再比较三种输入与四个成对判定。"""
    assert tuple(map(tuple,native["windows_s"])) == WINDOWS
    assert (native["bits"],native["gain"],native["beta_deg"],native["duration_s"],native["offset_16"]) == (16,8,39.375,.48,[0,8])
    assert native["permutation_56"]==3 and native["trace_decimation"]==1
    rates, deltas = {}, []
    refit=0
    for r in native["rows"]:
        v = r["truth_mrad_s"]
        assert v not in rates
        raw=rows[1,(0,8),v,"both"]
        assert native["ref_delay_s"]==raw["ref_delay_s"] and r["frames"]==816
        assert r["valid_frames"] == sum(all(flags) for flags in r["frame_flags"])
        assert r["ticks"] == 2611201
        assert (r["noise_seed"], r["dither_seeds"]) == (raw["noise_seed"], raw["dither_seeds"])
        rates[v],err=checked_rates(r,r["frame_time_s"])
        refit=max(err,refit)
        a=fits[1,(0,8),v,"both"]
        deltas.append(dict(truth_mrad_s=v,delta_mrad_s=[
            x-y if x is not None and y is not None else None for x,y in zip(rates[v],a)]))
    assert set(rates)==set(RATES)
    pairs = []
    for i,w in enumerate(WINDOWS):
        n=assess([rates[v][i] for v in RATES]); f=assess([fits[1,(0,8),v,"both"][i] for v in RATES])
        pairs.append(dict(window_s=w,native=n,fast=f,acceptance_matches=all(
            n[field]==f[field] for field in ("directions","zero","both_absolute","gain_pass","pair","all_three"))))
        expected_gain=native["pair"]["gain"][i]
        if n["gain"] is None:
            assert expected_gain is None
        else:
            assert abs(n["gain"]-expected_gain) < 1e-8
        for flag, native_flag in (("directions","directions_pass"), ("both_absolute","both_absolute_pass"),
                                  ("pair","pair_pass"), ("zero","zero_pass"), ("all_three","all_three_pass")):
            assert n[flag] == native["pair"][native_flag][i]
    return dict(rows=deltas,pairs=pairs,max_native_refit_delta_mrad_s=refit,
                max_native_minus_fast_mrad_s=max(
                    (abs(x) for row in deltas for x in row["delta_mrad_s"] if x is not None),default=None))


def main():
    here=Path(__file__).resolve().parent
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--folder",type=Path,default=here)
    cli.add_argument("--project",type=Path,default=here.parents[1],help="HRG_WA 工程根目录")
    args=cli.parse_args()
    rows,fits,result=sweep_scores(read(args.folder/"timing58_sweep.json"))
    previous=args.project/"research"/"adc_timing_calibration_20261126"/"timing56_holdout.json"
    result["replay56"]=replay_check(read(previous),rows,fits)
    result["native"]=native_check(read(args.folder/"timing58_native.json"),rows,fits)
    target=args.folder/"timing58_scoreboard.json"
    target.write_text(json.dumps(result,indent=2,allow_nan=False)+"\n",encoding="utf-8",newline="\n")
    print(f'{result["trajectories"]} 条轨迹，{result["frames"]} 帧，第56号前缀和原生对照已复算。')


if __name__=="__main__":
    main()
