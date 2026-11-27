"""从逐轨速率复算校准前后的方向、增益、零速和有效覆盖。保留全部计划工况作分母。"""
from argparse import ArgumentParser
from itertools import product
import json
import math
from pathlib import Path


ANGLES = (28.125, 61.875)
OFFSETS = ((0, 0), (0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (-1, -1), (0, 8))
RATES = (-.3, 0., .3)
WINDOWS = ((.02, .06), (.16, .24))


def score(rows, window):
    """零速与正负分别评分，方向使用严格符号。未发布的样本不能赢得任何分数。"""
    values = [r["rate_mrad_s"][window] for r in rows]
    negative, zero, positive = values
    zero_ok = zero is not None and abs(zero) <= .25
    if negative is None or positive is None:
        return dict(rates_mrad_s=values, gain=None, midpoint_mrad_s=None,
                    directions=False, absolute_pair=False, pair=False, zero=zero_ok, all_three=False)
    gain = (positive - negative) / .6
    directions = negative < 0 < positive
    absolute = abs(negative + .3) <= .25 and abs(positive - .3) <= .25
    pair_ok = absolute and directions and abs(gain - 1) <= .05
    return dict(rates_mrad_s=values, gain=gain, midpoint_mrad_s=(positive+negative)/2,
                directions=directions, absolute_pair=absolute, pair=pair_ok, zero=zero_ok,
                all_three=pair_ok and zero_ok)


def verify(data):
    assert tuple(map(tuple, data["windows_s"])) == WINDOWS and data["sample_rate_Hz"] == 5440000
    assert (data["duration_s"],data["noise_input_rms_V"],data["dither_rms_LSB"]) == (.24,1e-5,.5)
    indexed = {}
    reference_delays = {}
    for r in data["rows"]:
        bits, beta, offset, corrected, truth = (r["bits"], r["beta_deg"], tuple(r["offset_16"]),
                                                bool(r["calibrated"]), r["truth_mrad_s"])
        assert isinstance(r["calibrated"], bool)
        key = bits, beta, offset, corrected, truth
        assert key not in indexed, key
        indexed[key] = r
        identity = (bits, offset)
        delay = tuple(r["ref_delay_s"])
        assert r["ref_ok"] and len(delay) == 2 and all(math.isfinite(x) for x in delay)
        assert reference_delays.setdefault(identity, delay) == delay, "留出期间校准量有变化"
        assert r["frames"] == 408 and 0 <= r["valid_frames"] <= r["frames"]
        assert min(r["adc_clip_ticks"], r["dac_clip_ticks"]) >= 0
        usable = r["valid_frames"] == r["frames"] and not (r["adc_clip_ticks"] or r["dac_clip_ticks"])
        assert len(r["rate_mrad_s"]) == len(r["error_mrad_s"]) == 2
        for value, error in zip(r["rate_mrad_s"], r["error_mrad_s"]):
            if usable:
                assert math.isfinite(value) and math.isclose(value-truth, error, abs_tol=1e-10)
            else:
                assert value is None and error is None
    assert set(indexed) == set(product((12, 16), ANGLES, OFFSETS, (False, True), RATES))
    cases = []
    for bits, beta, offset in product((12, 16), ANGLES, OFFSETS):
        raw, corrected = ([indexed[bits, beta, offset, fixed, v] for v in RATES] for fixed in (False, True))
        # 各配对组的三种速率使用不同的噪声流；同一真值前后使用同一流。
        seeds = [(r["noise_seed"],*r["dither_seeds"]) for r in raw]
        assert all(len(set(s)) == len(RATES) for s in zip(*seeds))
        assert seeds == [(r["noise_seed"],*r["dither_seeds"]) for r in corrected]
        for w, window in enumerate(WINDOWS):
            cases.append(dict(bits=bits, beta_deg=beta, offset_16=list(offset), window_s=list(window),
                              raw=score(raw, w), corrected=score(corrected, w)))
    summary = []
    for bits, window, tag in product((12, 16), WINDOWS, ("raw","corrected")):
        picked = [c[tag] for c in cases if c["bits"] == bits and c["window_s"] == list(window)]
        summary.append(dict(bits=bits, window_s=list(window), arm=tag, planned=len(picked),
                            **{k:sum(r[k] for r in picked) for k in ("directions","absolute_pair","pair","zero","all_three")}))
    return dict(trajectories=len(indexed), scheduled_frames=sum(r["frames"] for r in indexed.values()),
                valid_frames=sum(r["valid_frames"] for r in indexed.values()),
                adc_clip_ticks=sum(r["adc_clip_ticks"] for r in indexed.values()),
                dac_clip_ticks=sum(r["dac_clip_ticks"] for r in indexed.values()),
                summary=summary, cases=cases)


def heldout(data, sweep):
    """三轮循环置换保持同一时差的校准量冻结；零、负、正每个真值都看到同三组噪声。"""
    rows = data["rows"]
    for field in ("windows_s","sample_rate_Hz","duration_s","noise_input_rms_V","dither_rms_LSB","ref_seed"):
        assert data[field] == sweep[field]
    offset_set = ((0,0), (0,8))
    refs = {(r["bits"], tuple(r["offset_16"])):r["ref_delay_s"] for r in sweep["rows"]}
    prior_seeds = {r["noise_seed"] for r in sweep["rows"]}
    index = {}
    for r in rows:
        k = (r["bits"], tuple(r["offset_16"]), r["permutation"], bool(r["calibrated"]), r["truth_mrad_s"])
        assert k not in index and r["beta_deg"] == 39.375 and r["ref_ok"]
        assert r["noise_seed"] not in prior_seeds and refs[k[:2]] == r["ref_delay_s"]
        assert r["frames"] == 408 and 0 <= r["valid_frames"] <= r["frames"]
        eligible = r["valid_frames"] == 408 and r["adc_clip_ticks"] == r["dac_clip_ticks"] == 0
        for v, e in zip(r["rate_mrad_s"],r["error_mrad_s"],strict=True):
            assert ((v is None and e is None) if not eligible else math.isclose(v-k[-1],e,abs_tol=1e-10))
        index[k] = r
    assert set(index) == set(product((12,16), offset_set, (1,2,3), (False,True), RATES))
    records = []
    seeds = {r["noise_seed"] for r in rows}
    assert len(seeds) == 3
    for bits, offset, corrected in product((12,16),offset_set,(False,True)):
        for v in RATES:
            assert {index[bits,offset,p,corrected,v]["noise_seed"] for p in (1,2,3)} == seeds
        for p in (1,2,3):
            group = [index[bits,offset,p,corrected,v] for v in RATES]
            assert {r["noise_seed"] for r in group} == seeds
            for r in group:
                peer=index[bits,offset,p,not corrected,r["truth_mrad_s"]]
                assert (r["noise_seed"],r["dither_seeds"]) == (peer["noise_seed"],peer["dither_seeds"])
            for w, window in enumerate(WINDOWS):
                records.append(dict(bits=bits,offset_16=list(offset),permutation=p,corrected=corrected,
                                    window_s=list(window),**score(group,w)))
    return dict(trajectories=len(rows), valid_frames=sum(r["valid_frames"] for r in rows),
                adc_clip_ticks=sum(r["adc_clip_ticks"] for r in rows),
                dac_clip_ticks=sum(r["dac_clip_ticks"] for r in rows), cases=records)


def native_check(native, sweep):
    """逐拍原生对拍和加速核的速率比较分别统计，保留门限附近的实际差值。"""
    runs = native["runs"]
    assert len(runs) == 7 and len([r for r in runs if r["seconds"] == .006]) == 4
    long_runs = {}
    deltas = []
    for r in runs:
        if r["arm"] == "unlocked":
            assert not r["ref_ok"] and r["candidate_frames"] == 10 and r["published_frames"] == 0
            continue
        assert r["events_compared"] and r["events_match"] and r["code_mismatch"] == 0
        assert r["ref_ok"] and r["published_frames"] == r["candidate_frames"]
        if r["seconds"] == .24:
            assert r["trace_decimation"] == 64 and r["candidate_frames"] == 408
            assert r["rate_delta_mrad_s"] < 1e-7
            truth=r["input_mrad_s"]
            other, = [x for x in sweep["rows"] if x["bits"]==16 and x["beta_deg"]==28.125
                      and x["offset_16"]==[0,8] and x["calibrated"] and x["truth_mrad_s"]==truth]
            long_runs[truth]=r
            deltas.append(dict(truth_mrad_s=truth, native_minus_fast_mrad_s=[
                a-b for a,b in zip(r["rate_mrad_s"],other["rate_mrad_s"])]))
        else:
            assert r["trace_decimation"] == 1 and r["candidate_frames"] == 10
    assert set(long_runs) == set(RATES)
    published=native["pair_16b_corrected"]
    for w in range(2):
        result=score([long_runs[v] for v in RATES], w)
        assert math.isclose(result["gain"],published["gain"][w],abs_tol=1e-12)
        assert (result["directions"],result["pair"],result["zero"]) == (
            published["directions_pass"][w],published["pair_pass"][w],published["zero_pass"][w])
    return dict(runs=len(runs), long_run_differences=deltas, native_pair=published)


if __name__ == "__main__":
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("--folder", type=Path, default=Path(__file__).resolve().parent)
    args = cli.parse_args()
    data = json.loads((args.folder/"timing56_sweep.json").read_text(encoding="utf-8"))
    result = verify(data)
    result["heldout"] = heldout(json.loads((args.folder/"timing56_holdout.json").read_text(encoding="utf-8")),data)
    result["native"] = native_check(json.loads((args.folder/"timing56_native.json").read_text(encoding="utf-8")),data)
    (args.folder/"timing56_scoreboard.json").write_text(
        json.dumps(result, indent=2, allow_nan=False)+"\n", encoding="utf-8", newline="\n")
    for group in result["summary"]:
        print(group)
