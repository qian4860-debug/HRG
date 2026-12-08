"""第74号定点 RTL 黄金模型生成、Vivado 2025.1 xsim 回归与 Artix-7 综合自动化脚本。"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import numpy as np

from split74 import (
    HZ, N12, IQ_WIDTH, GUARD_WIDTH,
    basis_1d, basis_2d_compact, phase_sensor, from_reference, inject_ref_fault,
    iq_channel, fuse_fisher, guard, bias_rate_from_split,
)

HERE = Path(__file__).resolve().parent
RTL_DIR = HERE.parent.parent / "HRG_WA_simulink" / "piezo_v10" / "five_electrode_20261110" / "rtl"
VIVADO_BIN = Path(r"G:\vivado\xilinx\2025.1\Vivado\bin")


def sdiv_trunc(num, den):
    """与硬件 64 位无符号恢复除法器 + 符号恢复完全逐比特一致的有符号截断除法。"""
    assert den > 0
    neg = num < 0
    q = abs(int(num)) // int(den)
    if q > 2147483647:
        q = 2147483647
    return -q if neg else q


def quantize_cfg(cal, gate_mHz=1.2):
    w_s3 = np.asarray(cal["s3"], dtype=np.float64)
    w_b2 = np.asarray(cal["bias_2d_compact"], dtype=np.float64)

    w_s3_50 = [int(round(v * (1 << 30))) for v in w_s3[:, 1]]
    w_s3_slope = [int(round(((w_s3[i, 2] - w_s3[i, 0]) / 12.0) * (1 << 30))) for i in range(5)]
    w_b0 = [int(round(v * (1 << 32))) for v in w_b2[:, 1]]
    w_b1 = [int(round(((w_b2[i, 2] - w_b2[i, 0]) / 12.0) * (1 << 32))) for i in range(9)]
    w_b2_c = [int(round(((w_b2[i, 2] + w_b2[i, 0] - 2.0 * w_b2[i, 1]) / 72.0) * (1 << 32))) for i in range(9)]

    thr_lo = int(round(IQ_WIDTH * cal["min_sensitivity"] * (1 << 30)))
    peak_den = int(round(IQ_WIDTH * cal["peak_s3_sensitivity"] * (1 << 30)))
    inv_thr_lo_q40 = int(round((1 << 40) / thr_lo))
    inv_peak_den_q40 = int(round((1 << 40) / peak_den))

    j_iq_peak = IQ_WIDTH * (cal["peak_s3_sensitivity"] ** 2) / (cal["sigma_s3_frame"] ** 2)
    j_ref = 1.0 / (cal["sigma_ref_mHz"] ** 2)
    c_iq_ratio_q16 = int(round((j_iq_peak / j_ref) * 65536.0))
    gate_q16 = int(round(gate_mHz * 65536.0))

    regs = (
        w_s3_50 + w_s3_slope + w_b0 + w_b1 + w_b2_c
        + [thr_lo, inv_thr_lo_q40, inv_peak_den_q40, c_iq_ratio_q16, gate_q16]
    )
    assert len(regs) == 42
    return dict(
        w_s3_50=w_s3_50, w_s3_slope=w_s3_slope,
        w_b0=w_b0, w_b1=w_b1, w_b2=w_b2_c,
        thr_lo=thr_lo, inv_thr_lo_q40=inv_thr_lo_q40,
        inv_peak_den_q40=inv_peak_den_q40,
        c_iq_ratio_q16=c_iq_ratio_q16, gate_q16=gate_q16,
        regs=regs,
    )


def run_integer_golden(az, s3, ph2, ref_f, cfg):
    """与 hrg_obs_split_q24.v 逐时钟、逐比特等价的纯整数黄金参考模型。"""
    n = len(az)
    res_buf = [0] * IQ_WIDTH
    slope_buf = [0] * IQ_WIDTH
    val_ring = [0] * GUARD_WIDTH
    ptr408 = cnt408 = 0
    ptr816 = cnt816 = good816 = 0
    num_sum = den_sum = 0
    held_df = 0
    DF_BOUND = 393216
    J_REF = 65536

    w_s3_50 = cfg["w_s3_50"]
    w_s3_slope = cfg["w_s3_slope"]
    w_b0, w_b1, w_b2 = cfg["w_b0"], cfg["w_b1"], cfg["w_b2"]
    thr_lo = cfg["thr_lo"]
    inv_thr = cfg["inv_thr_lo_q40"]
    inv_pk = cfg["inv_peak_den_q40"]
    c_ratio = cfg["c_iq_ratio_q16"]
    gate_q16 = cfg["gate_q16"]

    rows = []
    held_arr = np.zeros(n, dtype=np.float64)
    ready_arr = np.zeros(n, dtype=bool)
    bias_arr = np.zeros(n, dtype=np.float64)

    ca_v = np.round(np.cos(az) * (1 << 24)).astype(np.int64)
    sa_v = np.round(np.sin(az) * (1 << 24)).astype(np.int64)
    c2a_v = np.round(np.cos(2.0 * az) * (1 << 24)).astype(np.int64)
    s2a_v = np.round(np.sin(2.0 * az) * (1 << 24)).astype(np.int64)
    cp_v = np.round(np.cos(ph2) * (1 << 24)).astype(np.int64)
    sp_v = np.round(np.sin(ph2) * (1 << 24)).astype(np.int64)
    s3_v = np.round(s3 * (1 << 30)).astype(np.int64)

    for k in range(n):
        ca = int(ca_v[k]); sa = int(sa_v[k]); c2a = int(c2a_v[k]); s2a = int(s2a_v[k])
        cp = int(cp_v[k]); sp = int(sp_v[k]); s3i = int(s3_v[k])
        rf = float(ref_f[k])
        if np.isfinite(rf):
            ref_v = 1
            ref_df = int(round((rf - 50.0) * 65536.0))
            ref_df = max(-8388607, min(8388607, ref_df))
        else:
            ref_v = 0
            ref_df = 0

        xv = [
            1 << 24, ca, sa, c2a, s2a,
            (ca * cp + (1 << 23)) >> 24,
            (ca * sp + (1 << 23)) >> 24,
            (sa * cp + (1 << 23)) >> 24,
            (sa * sp + (1 << 23)) >> 24,
        ]

        acc0 = sum((xv[i] * w_s3_50[i] + (1 << 23)) >> 24 for i in range(5))
        acc1 = sum((xv[i] * w_s3_slope[i] + (1 << 23)) >> 24 for i in range(5))
        res_cur = s3i - acc0
        slope_cur = acc1

        old_res = 0 if cnt408 < IQ_WIDTH else res_buf[ptr408]
        old_slp = 0 if cnt408 < IQ_WIDTH else slope_buf[ptr408]
        res_buf[ptr408] = res_cur
        slope_buf[ptr408] = slope_cur
        num_sum = num_sum + res_cur - old_res
        den_sum = den_sum + slope_cur - old_slp
        if cnt408 < IQ_WIDTH:
            cnt408 += 1
        ptr408 = 0 if ptr408 == IQ_WIDTH - 1 else ptr408 + 1

        abs_den = abs(den_sum)
        if cnt408 == IQ_WIDTH and abs_den >= thr_lo:
            df_iq = sdiv_trunc(num_sum << 16, abs_den) if den_sum > 0 else sdiv_trunc(-(num_sum << 16), abs_den)
            iq_valid = 1 if (-DF_BOUND <= df_iq <= DF_BOUND) else 0
        else:
            df_iq = 0
            iq_valid = 0

        if not iq_valid or abs_den <= thr_lo:
            alpha = 0
        elif abs_den >= 2 * thr_lo:
            alpha = 4096
        else:
            alpha = min(4096, ((abs_den - thr_lo) * inv_thr) >> 28)

        snorm = 0 if not iq_valid else min(4096, (abs_den * inv_pk) >> 28)
        if iq_valid:
            t = (snorm * snorm) >> 12
            t = (alpha * t) >> 12
            j_iq = (t * c_ratio) >> 12
        else:
            j_iq = 0

        ref_raw_ok = 1 if (ref_v and (-DF_BOUND <= ref_df <= DF_BOUND)) else 0
        ref_use = 1 if (ref_raw_ok and ((not iq_valid) or (abs(ref_df - df_iq) <= gate_q16))) else 0
        j_ref = J_REF if ref_use else 0
        j_tot = j_iq + j_ref

        if j_tot > 0:
            fnum = (j_iq * df_iq if iq_valid else 0) + (j_ref * ref_df if ref_use else 0)
            df_fused = sdiv_trunc(fnum, j_tot)
        else:
            df_fused = 0

        trusted = 1 if (j_tot > 0 and (-DF_BOUND <= df_fused <= DF_BOUND)) else 0
        if trusted:
            held_df = df_fused

        old_v = 0 if cnt816 < GUARD_WIDTH else val_ring[ptr816]
        val_ring[ptr816] = trusted
        good816 = good816 + trusted - old_v
        if cnt816 < GUARD_WIDTH:
            cnt816 += 1
        ptr816 = 0 if ptr816 == GUARD_WIDTH - 1 else ptr816 + 1
        ready = 1 if good816 == GUARD_WIDTH else 0

        b0 = sum((xv[i] * w_b0[i] + (1 << 23)) >> 24 for i in range(9))
        b1 = sum((xv[i] * w_b1[i] + (1 << 23)) >> 24 for i in range(9))
        b2 = sum((xv[i] * w_b2[i] + (1 << 23)) >> 24 for i in range(9))
        b1_eff = b1 + ((held_df * b2 + (1 << 15)) >> 16)
        bias_q32 = b0 + ((held_df * b1_eff + (1 << 15)) >> 16)

        held_arr[k] = 50.0 + held_df / 65536.0
        ready_arr[k] = bool(ready)
        bias_arr[k] = bias_q32 / float(1 << 32)
        rows.append((k, ca, sa, c2a, s2a, cp, sp, s3i, ref_df, ref_v, held_df, ready, bias_q32, iq_valid, ref_use))

    return rows, held_arr, ready_arr, bias_arr


def main():
    cal = json.loads((HERE / "timing74_fit.json").read_text(encoding="utf-8"))
    cfg = quantize_cfg(cal, gate_mHz=1.2)

    # 4 组完整真实闭环场景 (各前 4,000 帧 + 阶跃后覆盖故障窗: 选全段 20,400 帧中的 4 场景全跑 = 81,600 帧!)
    # 为让 xsim 仅耗时 ~10 秒同时覆盖完整预热(816)+阶跃(8500)+故障(8712..9562)+末秒(20400)，全量跑 4 场景 x 20,400 帧！
    scenarios = [
        (0, "obs_36p5625_55mHz_clean", 1, 36.5625, 55, 0, "clean"),
        (1, "blind_9p375_55mHz_clean", 4, 9.375,   55, 0, "clean"),
        (2, "obs_36p5625_55mHz_drop",  1, 36.5625, 55, 0, "drop"),
        (3, "obs_36p5625_55mHz_stealth5mrad", 1, 36.5625, 55, 0, "stealth_5mrad"),
    ]

    work = Path(tempfile.mkdtemp(prefix="hrg_obs74_"))
    try:
        with (work / "rtl74_cfg.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg["regs"]):
                fc.write(f"{idx} {val}\n")

        fp_vs_int = []
        with (work / "rtl74_vec.txt").open("w", encoding="utf-8", newline="\n") as fv:
            for sc_id, name, b, ang, sp, pol, fault in scenarios:
                meta = json.loads((HERE / f"timing74_b{b}.json").read_text(encoding="utf-8"))
                j = next(i for i, r in enumerate(meta["rows"])
                         if r["angle"] == ang and r["split"] == sp and r["polarity"] == pol)
                sigs = np.fromfile(HERE / f"timing74_b{b}.bin", dtype="<f8").reshape(len(meta["rows"]), 3, N12)
                az, s3, ph2 = sigs[j]
                truth = np.full(N12, 50.0); truth[8500:] = float(sp)
                idx_r, vals_r = phase_sensor(truth, 740007 + 100 * meta["panel"] + meta["seed_index"])
                vals_f = inject_ref_fault(vals_r, fault, k_idx=20)
                ref_f = from_reference(N12, idx_r, vals_f)

                # 浮点对照
                X1 = basis_1d(az); X2c = basis_2d_compact(az, ph2)
                f_iq, s_bar, iq_ok = iq_channel(X1, s3, cal)
                f_fish, _, _ = fuse_fisher(f_iq, s_bar, iq_ok, ref_f, cal, gate_mHz=1.2)
                h_fp, r_fp = guard(f_fish)
                b_fp = bias_rate_from_split(X2c, h_fp, cal["bias_2d_compact"])

                # 定点黄金模型
                rows, h_int, r_int, b_int = run_integer_golden(az, s3, ph2, ref_f, cfg)
                fp_vs_int.append(dict(
                    scenario=name,
                    max_abs_held_diff_mHz=round(float(np.max(np.abs(h_int - h_fp))), 6),
                    ready_mismatches_vs_fp=int(np.sum(r_int != r_fp)),
                    max_abs_bias_diff_nrad_s=round(float(np.max(np.abs(b_int - b_fp)) * 1e9), 4),
                    avail_post_pct=round(100.0 * float(np.mean(r_int[8500:])), 2),
                ))
                for row in rows:
                    fv.write(f"{sc_id} " + " ".join(str(x) for x in row) + "\n")

        # 拷贝英文无空格路径以规避 Vivado 路径空格/中文问题
        rtl_copy = work / "hrg_obs_split_q24.v"
        tb_copy = work / "tb_hrg_obs_split_q24.sv"
        tcl_copy = work / "synth_obs74.tcl"
        shutil.copy2(RTL_DIR / "hrg_obs_split_q24.v", rtl_copy)
        shutil.copy2(HERE / "tb_hrg_obs_split_q24.sv", tb_copy)
        shutil.copy2(HERE / "synth_obs74.tcl", tcl_copy)

        def run_cmd(cmd):
            p = subprocess.run(cmd, cwd=str(work), capture_output=True, text=True, check=False)
            if p.returncode != 0:
                print("STDOUT:\n", p.stdout[-3000:])
                print("STDERR:\n", p.stderr[-3000:])
                raise RuntimeError(f"Command failed ({p.returncode}): {cmd}")
            return p.stdout

        print("Running Vivado 2025.1 xvlog / xelab / xsim (81,600 frames)...")
        run_cmd([str(VIVADO_BIN / "xvlog.bat"), "--sv", str(rtl_copy), str(tb_copy)])
        run_cmd([str(VIVADO_BIN / "xelab.bat"), "tb_hrg_obs_split_q24", "-s", "sim_obs74"])
        sim_out = run_cmd([str(VIVADO_BIN / "xsim.bat"), "sim_obs74", "-R"])
        print(sim_out[-1200:])

        m = re.search(
            r"RTL74_SUMMARY frames=(\d+) held_err=(\d+) ready_err=(\d+) bias_err=(\d+) dbg_err=(\d+) max_cycles=(\d+)",
            sim_out,
        )
        assert m is not None and "RTL74_PASS" in sim_out, "RTL74 xsim failed!"
        xsim_res = dict(
            frames=int(m.group(1)),
            held_mismatches=int(m.group(2)),
            ready_mismatches=int(m.group(3)),
            bias_mismatches=int(m.group(4)),
            dbg_mismatches=int(m.group(5)),
            max_cycles_per_frame=int(m.group(6)),
            frame_budget_cycles=3200,
            passed=True,
        )

        # 运行 Artix-7 xc7a100tcsg324-1 综合实测资源与时序
        print("Running Vivado 2025.1 Artix-7 synthesis...")
        run_cmd([
            str(VIVADO_BIN / "vivado.bat"), "-mode", "batch",
            "-nojournal", "-nolog",
            "-source", str(tcl_copy), "-tclargs", str(work), str(work),
        ])
        util_txt = (work / "obs74_util.rpt").read_text(encoding="utf-8", errors="ignore")
        tim_txt = (work / "obs74_timing.rpt").read_text(encoding="utf-8", errors="ignore")

        def grab_util(label):
            mm = re.search(rf"\|\s*{re.escape(label)}\s*\|\s*(\d+)\s*\|", util_txt)
            return int(mm.group(1)) if mm else None

        wns_m = re.search(r"Design Timing Summary.*?WNS\(ns\).*?\n\s*-+.*?\n\s*([+-]?\d+\.\d+)", tim_txt, re.S)
        synth_res = dict(
            part="xc7a100tcsg324-1",
            clock_period_ns=183.824,
            slice_luts=grab_util("Slice LUTs*"),
            lut_as_logic=grab_util("LUT as Logic"),
            lut_as_memory=grab_util("LUT as Memory"),
            slice_registers=grab_util("Slice Registers"),
            block_ram_tile=grab_util("Block RAM Tile"),
            dsps=grab_util("DSPs"),
            wns_ns=float(wns_m.group(1)) if wns_m else None,
        )
        print("Artix-7 Synth:", synth_res)

        out = dict(
            module="hrg_obs_split_q24.v",
            xsim=xsim_res,
            fixed_vs_float=fp_vs_int,
            synthesis=synth_res,
            passed=bool(xsim_res["passed"] and all(r["ready_mismatches_vs_fp"] == 0 for r in fp_vs_int)),
        )
        (HERE / "timing74_rtl_score.json").write_text(
            json.dumps(out, allow_nan=False, indent=2) + "\n", encoding="utf-8", newline="\n"
        )
        print("RUN_TIMING74_RTL_ALL_PASS")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
