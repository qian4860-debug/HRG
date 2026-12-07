"""提取第72号驱动支路综合结果。只归档设计指标和输入哈希，不带本机路径或主机名。"""
from pathlib import Path
import argparse
import re
import json
import hashlib

HERE=Path(__file__).resolve().parent
RTL=HERE.parents[1]/"HRG_WA_simulink/piezo_v10/five_electrode_20261110/rtl"


def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("out",type=Path)
    ap.add_argument("--rtl",type=Path,default=RTL)
    args=ap.parse_args()
    util=(args.out/"drive72_util.rpt").read_text(errors="replace")
    timing=(args.out/"drive72_timing.rpt").read_text(errors="replace")
    assert "hrg_def12_drive" in util and "xc7a100tcsg324-1" in util and "Synthesized" in util
    # 以利用率报告为准，综合后的逻辑合并会使原语计数与切片LUT计数不相等。
    def used(label):
        return int(re.search(r"\|\s*"+re.escape(label)+r"\*?\s*\|\s*(\d+)",util)[1])
    fields=("Slice LUTs","LUT as Logic","LUT as Memory","Slice Registers","DSPs","Block RAM Tile")
    counts={f:used(f) for f in fields}
    assert counts["Slice LUTs"]==counts["LUT as Logic"]+counts["LUT as Memory"]
    cells={k:float(v) for k,v in (x.split() for x in (args.out/"drive72_cells.txt").read_text().splitlines())}
    assert "checking unconstrained_internal_endpoints (0)" in timing
    assert counts["DSPs"]==cells["DSP48E1"]
    result={"tool":re.search(r"Vivado v[0-9.]+",util)[0],"part":"xc7a100tcsg324-1",
            "stage":"out_of_context_synthesis_only","clock_ns":183.824,"io_delays_constrained":False,
            "internal_slack_ns":cells["slack_ns"],"utilization":counts,
            "source_sha256_lf":{n:hashlib.sha256((args.rtl/n).read_bytes().replace(b"\r\n",b"\n")).hexdigest()
                                for n in ("hrg_dac_def12_q12.v","hrg_def12_drive.v")}}
    print(result)
    (HERE/"drive72_synth.json").write_text(json.dumps(result)+"\n",encoding="utf-8",newline="\n")


if __name__=="__main__":
    main()
