"""只读核对 R4.2 CAD/清单，按 R2 慢包络方程独立复算。非 Altium 编译或 Simulink 仿真。

Python 3.10+，依赖原资料中的 audit_dualboard_r4.py 和 HRG_PCB_Review/work。
默认只向标准输出写 JSON。加 --out <文件> 则将结果写入所选文件。
"""
from pathlib import Path
import argparse
import cmath
import csv
import hashlib
import json
import math
import sys
import xml.etree.ElementTree as ET
import zipfile

sys.dont_write_bytecode = True
STUDY = Path(r"G:\学习资料")
WA = STUDY / "HRG/HRG_WA"
DESIGN = Path(r"G:\HRG_WA")
R42 = DESIGN / "HRG_WA_Altium_DualBoard_R4_2"
R2 = DESIGN / "HRG_WA_Altium_DualBoard_R2/Simulation"
PARSER = WA / "research/pcb_r4_audit_20261206"
sys.path.insert(0, str(PARSER))
import audit_dualboard_r4 as cad


def sha(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def rows(file):
    with file.open(encoding="utf-8-sig", newline="") as f:
        return list(csv.reader(f))[1:]


def dims(pcb):
    x, y, x1, y1 = pcb.bbox()
    return [round((x1 - x) * 0.0254, 4), round((y1 - y) * 0.0254, 4)]


def sheet_labels(folder):
    # 只看当前分部。U9 等多分部器件的隐藏引脚若混入，会让同一脚被后一个分部覆盖。
    labels = {}
    for file in sorted(folder.glob("*.SchDoc")):
        sh = cad.sch.Sheet(str(file))
        refs = {r["OWNERINDEX"]: r["TEXT"] for r in sh.designators if r.get("NAME") == "Designator"}
        for pin in sh.pins:
            idx = pin["OWNERINDEX"]
            part = sh.records[int(idx) + 1]
            if pin.get("OWNERPARTID") not in (None, "-1", "0", part.get("CURRENTPARTID")):
                continue
            key = (refs[idx], pin["DESIGNATOR"])
            net = sh.pin_net(pin)
            if net and labels.get(key) and labels[key] != net:
                raise ValueError(f"同一物理脚有不同标签 {key}")
            labels[key] = net or labels.get(key)
    return labels


def check_board(side):
    folder = R42 / side
    file = next(folder.glob("*.PcbDoc"))
    pcb = cad.Pcb(str(file))
    ox, oy = pcb.bbox()[:2]
    parts = {c["designator"]: ((c["x"] - ox) * .0254, (c["y"] - oy) * .0254) for c in pcb.components}
    sch = cad.parse_all_schematics(str(folder))
    labels = sheet_labels(folder)
    pads = cad.decode_all_pads_v2(str(file))
    # 连接器机械焊盘 MP 可同名重复，实物焊盘数另计，针号核对只按电气引脚做。
    bypin = {(p["comp"], p["num"]): p for p in pads if p["num"] != "MP"}
    nets = {k: p["net"] or "NC" for k, p in bypin.items()}
    old = rows(folder / "器件与配置.csv")
    probes = rows(folder / "正面测点.csv")
    pinrows = rows(folder / "原理图逐针核对.csv")
    changes = {}
    for r in old:
        if r[0] not in parts:
            continue
        err = math.dist(tuple(map(float, r[4:6])), parts[r[0]])
        if err > .01:
            changes[r[0]] = round(err, 4)
    probe_changes = {}
    for r in probes:
        pin, start = ("1", 5) if side == "Analog" else (r[1], 4)
        pad = bypin[(r[0], pin)]
        actual = (pad["x_mm"] - ox * .0254, pad["y_mm"] - oy * .0254)
        given = tuple(map(float, r[start:start + 2]))
        err = math.dist(actual, given)
        if err > .01:
            probe_changes[r[0]] = {"csv": given, "pcb": [round(v, 4) for v in actual], "偏差": round(err, 4)}
    values = {r[0]: [r[2], sch["comps"][r[0]]["comment"]] for r in old
              if r[0] in sch["comps"] and r[2] != sch["comps"][r[0]]["comment"]}
    layers = cad.parse_tracks_by_layer(pcb.ole)
    return {
        "PcbDoc_SHA256": sha(file), "板框包围盒_mm": dims(pcb),
        "铜层数": cad.parse_board6_stackup(pcb.ole)["v7_chain_count"],
        "铜层Track条数": sum(v for k, v in layers.items() if 1 <= k <= 32 or 39 <= k <= 54),
        "流字节": {k: n for k, n in pcb.ole.streams if k in ("Vias6/Data", "Regions6/Data", "Polygons6/Data")},
        "SchDoc页数": len(sch["sheets"]), "PCB器件": len(parts), "网络": len(pcb.nets), "焊盘": len(pads),
        "原理图物理针": len(labels), "解析到标签": sum(bool(v) for v in labels.values()),
        "未解析到标签且PCB有网": sum(not v and nets.get(k) not in ("NC", None) for k, v in labels.items()),
        "非空标签差异": [[*k, v, nets.get(k)] for k, v in labels.items() if v and v != nets.get(k)],
        "器件表条数": len(old), "器件表缺失": sorted(parts.keys() - {r[0] for r in old}),
        "标值差异_CSV与SchDoc": values, "器件原点偏差数": len(changes), "器件原点偏差_mm": changes,
        "逐针表缺失": sorted(".".join(k) for k in labels.keys() - {(r[0], r[1]) for r in pinrows}),
        "网名差异_CSV与PCB": [[r[0], r[1], r[2], nets.get(tuple(r[:2]))] for r in pinrows
                            if r[2] != nets.get(tuple(r[:2]))],
        "测点条数": len(probes), "信号焊盘偏差数": len(probe_changes), "信号焊盘偏差_mm": probe_changes,
    }, nets


def replay(case, reverse_at=None, strategy="fixed", axis_error_deg=0.):
    """R2 check_dual_mode.m 的显式欧拉递推，Ts=1 ms。x、y 和双轴控制命令均为归一化量。"""
    ts, b, g = .001, .277, math.pi * 6800 / 30000
    rate = -.4 if case.endswith("neg") else .4
    k = 2 * b * rate
    ga, gb, gc, gd = (.98, 1.07, 1.03, .94) if case.endswith("gain") else (1.,) * 4
    da, db, dc, dd = (1, 3, 1, 2) if case.endswith("delay") else (0,) * 4
    x, y, iy = 1., 0., 0.
    motion, command, measured = [], [], []
    n = 5001 if reverse_at is None else reverse_at + 3001
    cosine, sine = 1., 0.
    for i in range(n):
        ftr = case.startswith("FTR") and (case != "FTR_to_WA" or i < 2000)
        if reverse_at is not None:
            ftr = i >= reverse_at
        motion.append((x, y))
        sx = gc * motion[max(0, i - dc)][0]
        sy = gd * motion[max(0, i - dd)][1]
        measured.append((sx, sy))
        if ftr:
            # 新对照只在切入 FTR 的一拍锁存测量轴角。其后角保持，按原增益控制并转回物理轴。
            if strategy == "nearest_x" and i == reverse_at:
                cosine = 1. if sx >= 0 else -1.
            if strategy == "capture" and i == reverse_at:
                axis = math.atan2(sy, sx) + math.radians(axis_error_deg)
                cosine, sine = math.cos(axis), math.sin(axis)
            rx, ry = cosine * sx + sine * sy, -sine * sx + cosine * sy
            ur, ut = g + 12 * (1 - rx), iy - 12 * ry
            ua, ub = cosine * ur - sine * ut, sine * ur + cosine * ut
            iy -= 36 * ts * ry
        else:
            scale = g + 8 * (1 - sx * sx - sy * sy)
            ua, ub = scale * sx, scale * sy
            iy = 0.
        command.append((ua, ub))
        a = ga * command[i - da][0] if i >= da else 0.
        d = gb * command[i - db][1] if i >= db else 0.
        x, y = (1 - g * ts) * x + k * ts * y + ts * a, (1 - g * ts) * y - k * ts * x + ts * d
    if reverse_at is None:
        if ftr:
            return sum(c[1] for c in command[4000:]) / 1001 / (2 * b)
        # 原九例的末 1 s 中无分支跨越，直接取两端角差。
        return (math.atan2(*measured[4000][::-1]) - math.atan2(*measured[-1][::-1])) / (2 * b)
    j = reverse_at
    report = sum(-sine * u + cosine * v for u, v in command[-1001:]) / 1001 / (2 * b)
    return {"切换_s": j * ts, "切换前模态相角_deg": math.degrees(math.atan2(*motion[j][::-1])),
            "切换命令跳变范数": math.dist(command[j - 1], command[j]),
            "跳变相对上拍命令倍数": math.dist(command[j - 1], command[j]) / math.hypot(*command[j - 1]),
            "切后3s包络最小值": min(math.hypot(*q) for q in motion[j:]),
            "切后末1s切向命令估速_rad_s": report}


def dual():
    model = R2 / "hrg_dual_mode_envelope.slx"
    with zipfile.ZipFile(model) as z:
        count = sum(len(list(ET.fromstring(z.read(f)).iter("Block"))) for f in z.namelist()
                    if f.startswith("simulink/systems/system_") and f.endswith(".xml"))
    cases = json.loads((R2 / "results.json").read_text(encoding="utf-8-sig"))["cases"]
    rates = {}
    for r in cases:
        ref = r["ftr_tail_rate_rad_s"] if r["final_mode"] else r["wa_tail_slope_rad_s"]
        value = replay(r["name"])
        rates[r["name"]] = {"原记录": ref, "本次": value, "差值绝对值": abs(value - ref)}
    trials = (2000, 7089, 14177)
    return {"slx_SHA256": sha(model), "slx静态块数": count, "R2九例末段速率_rad_s": rates,
            "新增WA转FTR_不含限幅": [replay("reverse", j) for j in trials],
            "切换时只选较近正负X轴_不含限幅": [replay("reverse", j, "nearest_x") for j in trials],
            "改用切换时测得的模态角_不含限幅": [replay("reverse", j, "capture") for j in trials],
            "锁存角误差敏感性_t14.177s": {f"{e}度": replay("reverse", 14177, "capture", e) for e in (1, 5, 15)},
            "锁存轴后加入原R2增益失配": [replay("reverse_gain", j, "capture") for j in trials]}


def small_signal():
    # 假定理想运放和交流地，分开记录运放输出与隔离电阻之后的端口。未包含驱动饱和或寄生。
    s = 2j * math.pi * 6800
    amp = 1 + (3010 / (1 + s * 3010 * 18e-12)) / (1000 + 1 / (s * 47e-6))
    iso = 1 / (1 + s * 100 * 600e-12)
    return {k: {"幅值": abs(v), "相角_deg": math.degrees(cmath.phase(v))}
            for k, v in [("4倍反馈网络", amp), ("100欧600pF隔离网络", iso), ("两者串联", amp * iso)]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    analog, ra = check_board("Analog")
    digital, ld = check_board("Digital")
    ffc = [[r, i] for r, l in (("J50", "J1"), ("J250", "J201")) for i in range(1, 51)
           if ra[r, str(i)] != ld[l, str(51 - i)]]
    power = rows(R42 / "供电线束.csv")
    ref = [STUDY / "资料/半球PCB/HRG_ASIC/HRG_R_resin/HRG_R_resin.PcbDoc",
           STUDY / "资料/半球PCB/4.HRG_v4/HRGpcbv4_2.PcbDoc",
           Path(r"D:\26流片\GAT2026-master\gat2026\hardware\PCB\DB1G_V103_TB\DB1G_V103_TB.PcbDoc")]
    out = {"范围": "只读解析，欧氏位置差大于0.01 mm计入。没有原生编译、布线、上电或重跑Simulink。",
           "原始板框包围盒_mm": {f.name: dims(cad.Pcb(str(f))) for f in ref if f.exists()},
           "Analog": analog, "Digital": digital, "两组FFC按51减针号网名差异": ffc,
           "供电线束未实测行数": sum(row[-1] == "未实测" for row in power),
           "6.8kHz理想小信号示例": small_signal(), "双模慢包络": dual()}
    data = json.dumps(out, ensure_ascii=False, indent=2, allow_nan=False) + "\n"
    if args.out:
        args.out.write_text(data, encoding="utf-8", newline="\n")
    else:
        sys.stdout.buffer.write(data.encode("utf-8"))


if __name__ == "__main__":
    main()
