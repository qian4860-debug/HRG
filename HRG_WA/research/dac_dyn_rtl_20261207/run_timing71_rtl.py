"""调用本机 Vivado 2025.1 (xvlog/xelab/xsim) 运行 hrg_dac_def12_q12.v 50帧比特精确回归。

用法：
    python research/dac_dyn_rtl_20261207/run_timing71_rtl.py
输出：
    research/dac_dyn_rtl_20261207/timing71_rtl_score.json
"""
import json
import shutil
import subprocess
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
RTL_SRC = PROJECT / "HRG_WA_simulink" / "piezo_v10" / "five_electrode_20261110" / "rtl" / "hrg_dac_def12_q12.v"
TB_SRC = HERE / "tb_hrg_dac_def12_q12.sv"
VIVADO_BIN = Path(r"G:\vivado\xilinx\2025.1\Vivado\bin")


def main():
    assert RTL_SRC.exists(), f"Missing RTL: {RTL_SRC}"
    assert TB_SRC.exists(), f"Missing TB: {TB_SRC}"
    cfg = json.loads((HERE / "rtl_cfg_q12.json").read_text(encoding="utf-8-sig"))

    with tempfile.TemporaryDirectory(prefix="def12_xsim_") as tmp:
        stage = Path(tmp)
        shutil.copyfile(RTL_SRC, stage / RTL_SRC.name)
        shutil.copyfile(TB_SRC, stage / TB_SRC.name)
        shutil.copyfile(HERE / "rtl_lut_q12.txt", stage / "rtl_lut_q12.txt")
        shutil.copyfile(HERE / "rtl_vec_50frames.txt", stage / "rtl_vec_50frames.txt")

        scalars = [
            cfg["gamma_rise_q12"][0], cfg["gamma_rise_q12"][1],
            cfg["gamma_fall_q12"][0], cfg["gamma_fall_q12"][1],
            cfg["ginv_rise_q12"][0],  cfg["ginv_rise_q12"][1],
            cfg["ginv_fall_q12"][0],  cfg["ginv_fall_q12"][1],
            cfg["glitch_q12"][0],     cfg["glitch_q12"][1],
        ]
        (stage / "rtl_cfg_scalars.txt").write_text(" ".join(str(int(x)) for x in scalars) + "\n", encoding="utf-8")

        def run_vivado(bat_name, *args):
            cmd = ["cmd", "/c", str(VIVADO_BIN / bat_name), *args]
            res = subprocess.run(cmd, cwd=stage, capture_output=True, text=True)
            if res.returncode != 0:
                print(res.stdout)
                print(res.stderr)
                raise RuntimeError(f"{bat_name} failed with code {res.returncode}")
            return res.stdout

        print("1) Compiling Verilog & SystemVerilog with Vivado xvlog...")
        run_vivado("xvlog.bat", RTL_SRC.name)
        run_vivado("xvlog.bat", "--sv", TB_SRC.name)

        print("2) Elaborating with Vivado xelab...")
        run_vivado("xelab.bat", "tb_hrg_dac_def12_q12", "-s", "sim_def12")

        print("3) Simulating 50 full TDM frames (160,000 clocks) with Vivado xsim...")
        out = run_vivado("xsim.bat", "sim_def12", "-runall")
        for line in out.splitlines():
            if "RTL_VERIFY_DONE" in line or "MISMATCH" in line or "ERROR" in line:
                print("  ", line)

        score_src = stage / "timing71_rtl_score.json"
        assert score_src.exists(), "Testbench did not write timing71_rtl_score.json!"
        score = json.loads(score_src.read_text(encoding="utf-8"))
        assert score["passed"] is True, score
        (HERE / "timing71_rtl_score.json").write_text(
            json.dumps(score, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n"
        )
        print("SUCCESS:", json.dumps(score, ensure_ascii=False))


if __name__ == "__main__":
    main()
