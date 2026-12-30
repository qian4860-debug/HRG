"""Read-only WA96 cross-check with the Python standard library, no MATLAB cache."""
import csv
import hashlib
import json
import math
from collections import defaultdict
from pathlib import Path

if not __debug__:
    raise RuntimeError("Run without -O to enable all checks")
here = Path(__file__).resolve().parent


def rows(stem):
    with (here / (stem + "96.csv")).open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def eq(x, y):
    assert math.isclose(float(x), float(y), abs_tol=1e-7, rel_tol=1e-10), (x, y)


def check():
    plan = json.loads((here / "protocol96.json").read_text(encoding="utf8"))["frozen"]
    assert [plan[n] for n in ("frameHz", "epoch", "good", "lateValid", "stopMsMax", "polePPMStrict")] == [1700, 1, 3400, 1700, 280, 50]
    cases = {r["source"]: r for r in rows("cases")}
    runs = defaultdict(list)
    for row in rows("runs"):
        seq = runs[row["source"]]
        a, b = int(row["first"]), int(row["last"])
        assert len(seq) == a <= b
        tick = tuple(int(row[k]) for k in ("valid", "epoch", "original", "candidate", "thermal", "pilot", "alarm"))
        assert tick[3] in (0, tick[2]) and tick[2] in (-1, 0, 1)
        assert tick[0] or tick[2] == 0
        seq.extend([tick] * (b - a + 1))
    assert len(cases) == 80 and set(cases) == set(runs)
    events = {(r["unit"], r["g"], int(r["event"]), int(r["rule"])): r for r in rows("events")}
    assert len(events) == 32
    ramps = {(r["Q"], int(r["slope"])): r for r in rows("ramps")}
    assert len(ramps) == 8
    ols = {}
    for r in rows("ols"):
        n = int(r["n"])
        assert n == 1700
        cov = float(r["sumIndexDelta"]) - (n-1)*float(r["sumDelta"])/2
        ols[r["source"]] = cov * 1700e6 * 12 / (n*(n*n-1))
        eq(ols[r["source"]], cases[r["source"]]["rate"])
    assert len(ols) == 60
    for name, seq in runs.items():
        r = cases[name]
        assert len(seq) == int(r["frames"]) + 1
        assert max(x[1] for x in seq) == int(r["epoch"])
        assert sum(x[4] != y[4] for x, y in zip(seq, seq[1:])) == int(r["thermalTransitions"])
        ix = next((i for i, x in enumerate(seq) if x[0]), len(seq))
        assert sum(1-x[0] for x in seq[ix:]) == int(r["gaps"])
        if ix < len(seq):
            eq(ix/1700, r["first_s"])
        else:
            assert math.isnan(float(r["first_s"]))
        window = seq[-1700:] if r["stage"] in ("A", "H", "X") else seq[2041:3741]
        for k, j in (("valid", 0), ("thermal", 4), ("pilot", 5), ("alarm", 6)):
            assert sum(x[j] for x in window) == int(r[k])
        if name in ols:
            target = int(r["omega"])//10
            for j, fields in [(2, ("good", "rev", "fls")), (3, ("vetoGood", "vetoRev", "vetoFls"))]:
                counts = [sum(x[j]*target > 0 for x in window), sum(x[j]*target < 0 for x in window),
                          sum(target == 0 and x[j] != 0 for x in window)]
                assert counts == [int(r[f]) for f in fields]
        if r["stage"] == "D":
            a = ramps[r["Q"], int(name.split("_t")[1].split("_")[0])]
            assert int(a["valid"]) == sum(x[0] for x in seq[1:])
            for j, f in [(2, "fls"), (3, "vetoFls")]:
                assert int(a[f]) == sum(x[j] != 0 for x in seq[1:])
        if r["stage"] != "E":
            continue
        for i, goal in enumerate([-1, 0, -1, 1]):
            start = 3740 + i*2720
            segment = seq[start:start+2720]
            for j in [0, 1]:
                a = events[r["unit"], r["g"], i+1, j]
                out = [x[2+j] for x in segment]
                hits = [k for k, v in enumerate(out) if v == goal]
                eq(hits[0]/1.7, a["first_ms"])
                eq(next(k for k in hits if out[k:k+85] == [goal]*85)/1.7, a["stable50_ms"])
                eq(max([0]+[k+1 for k, v in enumerate(out) if v != goal])/1.7, a["settle_ms"])
                assert sum(x[0] and x[2+j] == goal for x in segment[-1700:]) == int(a["lateValidOK"])
                assert sum(v*goal < 0 for v in out) == int(a["wrong"])
                assert sum(goal == 0 and v != 0 for v in out) == int(a["falseStop"])
                assert sum(goal != 0 and v == 0 for v in out) == int(a["missing"])
    primary = passed = 0
    for p in rows("pairs"):
        same = [r for r in cases.values() if all(r[k] == p[k] for k in ("stage", "unit", "g", "cal", "Q"))]
        same.sort(key=lambda r: int(r["omega"]))
        assert [int(r["omega"]) for r in same] == [-10, 0, 10]
        lo, z, hi = (ols[r["source"]] for r in same)
        scale = (hi-lo)/20*100-100
        eq(z, p["zero"])
        eq(scale, p["scalePct"])
        ok = abs(z) <= 2 and abs(scale) <= 2 and all(
            int(r["valid"]) == 1700 and int(r["epoch"]) == 1 and not int(r["alarm"]) and not int(r["clips"]) for r in same)
        for fields in (("good", "fls", "rev", "strict"), ("vetoGood", "vetoFls", "vetoRev", "vetoStrict")):
            good, fls, rev = (sum(int(r[f]) for r in same) for f in fields[:3])
            assert int(p[fields[3]]) == (ok and good == 3400 and fls+rev == 0)
        if p["stage"] != "X":
            primary += 1
            passed += int(p["strict"])
    bad = defaultdict(list)
    for r in rows("poleFrames"):
        name, k = r["source"], int(r["frame"])
        if k < 2890:
            continue
        d = -.0006 if cases[name]["g"] == "7" else .0006
        err = max(abs(float(r["fit"+j])/float(r["p"+j.lower()])/(1+sign*d)-1) for j, sign in (("A",1), ("B",-1)))
        bad[name].append(err*1e6 >= 50 or not int(r["pilot"]))
    for p in rows("poles"):
        name, = [n for n in bad if all(cases[n][k] == p[k] for k in ("unit","g","omega"))]
        assert sum(bad[name]) == int(p["bad"])
        eq(max([0]+[k+1 for k,b in enumerate(bad[name]) if b])/1.7, p["lastBad_ms"])
    hot = {int(r["frame"]):r for r in rows("hotFrames") if r["source"] == "old_30000"}
    assert float(hot[486]["q"]) > 38000 and float(hot[488]["fc"]) < -15
    assert [int(hot[i]["thermal"]) for i in [343,485,486]] == [1,1,0]
    s = json.loads((here/"summary96.json").read_text(encoding="utf8"))
    assert (primary, passed) == (18, s["strictPairs"]) and s["primaryPairs"] == primary
    assert sum(map(len, runs.values())) == s["checks"]["allTicksInclInitial"]
    for rule in range(2):
        ev = [a for a in events.values() if int(a["rule"]) == rule]
        stops = [a for a in ev if int(a["event"]) == 2]
        assert sum(float(a["settle_ms"]) <= 280 for a in stops) == s["E"][rule]["settledStopWithin280"]
        assert sum(int(a["lateValidOK"]) == 1700 for a in ev) == s["E"][rule]["latePass"]
    print(f'{len(runs)} traces, {sum(map(len, runs.values()))} ticks, {len(events)} event records, strict {passed}/{primary}')


def hashes():
    index = json.loads((here / "models96_sha256.json").read_text(encoding="utf8"))
    def digest(p):
        return hashlib.sha256(p.read_bytes()).hexdigest()
    for key, total in [("originalSLX",116), ("newSLX",3)]:
        assert len(index[key]) == total
        for name, sha in index[key].items():
            assert digest(here.parents[1]/name) == sha, name
    for name, sha in index["evidence"].items():
        assert digest(here/name) == sha, name
    print("119 model files and archived evidence hashes matched")


if __name__ == "__main__":
    check()
    hashes()
