"""第75号单芯片统一数字后端 (hrg_five_wa_top.v) 与升级版 hrg_obs_split_q24.v 全量 RTL 验证脚本：
1. 回归第74号 lin_trend_en=0 (81,600帧) 确保零破坏性回归；
2. 检验 lin_trend_en=1 零斜坡滞后线性趋势模式 (4场景 81,600帧) 零差；
3. 运行 hrg_five_wa_top 实时 26 状态 SV 机电闭环 (160,000 时钟 = 50 TDM 帧)，独立整数逐帧复算
   DEF12 驱动码、零 CORDIC 代数 Stokes 提取器、观测融合与因果校正角 (要求全 0 差)；
4. 运行 Artix-7 xc7a100tcsg324-1 整机综合并解析分层资源与 5.44 MHz 时序裕量。
"""
import json
import math
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RTL_DIR = ROOT / "HRG_WA_simulink" / "piezo_v10" / "five_electrode_20261110" / "rtl"
P71_DIR = HERE.parent / "dac_dyn_rtl_20261207"
P72_DIR = HERE.parent / "dac_memory_20261207"
P74_DIR = HERE.parent / "obs_split_comp_20261208"
VIVADO_BIN = Path(r"G:\vivado\xilinx\2025.1\Vivado\bin")
MATLAB_EXE = Path(r"G:\matlab\bin\matlab.exe")

sys.path.insert(0, str(P74_DIR))
import run_timing74_rtl as r74  # noqa: E402
import split74  # noqa: E402


def sdiv_trunc(num, den):
    assert den > 0
    neg = num < 0
    q = abs(int(num)) // int(den)
    if q > 2147483647:
        q = 2147483647
    return -q if neg else q


def isqrt64(n):
    assert n >= 0
    return math.isqrt(int(n))


def mul_q24(a, b):
    return (int(a) * int(b) + (1 << 23)) >> 24


def run_obs_golden_v3(az, s3, ph2, ref_f, cfg, lin_trend_en):
    """与 hrg_obs_split_q24.v v3 (双204半窗环缓) 逐比特等价的纯整数黄金模型。"""
    n = len(az)
    HALF_W = 204
    IQ_WIDTH = 408
    GUARD_WIDTH = 816
    DF_BOUND = 393216
    J_REF = 65536

    h2_res = [0] * HALF_W; h2_slp = [0] * HALF_W
    h1_res = [0] * HALF_W; h1_slp = [0] * HALF_W
    val_ring = [0] * GUARD_WIDTH
    ptr204 = cnt408 = ptr816 = cnt816 = good816 = 0
    num_h2 = den_h2 = num_h1 = den_h1 = 0
    held_df = 0

    w_s3_50, w_s3_slope = cfg["w_s3_50"], cfg["w_s3_slope"]
    w_b0, w_b1, w_b2 = cfg["w_b0"], cfg["w_b1"], cfg["w_b2"]
    thr_lo = cfg["thr_lo"]; inv_thr = cfg["inv_thr_lo_q40"]
    inv_pk = cfg["inv_peak_den_q40"]; c_ratio = cfg["c_iq_ratio_q16"]
    gate_q16 = cfg["gate_q16"]

    ca_v = np.round(np.cos(az) * (1 << 24)).astype(np.int64)
    sa_v = np.round(np.sin(az) * (1 << 24)).astype(np.int64)
    c2a_v = np.round(np.cos(2.0 * az) * (1 << 24)).astype(np.int64)
    s2a_v = np.round(np.sin(2.0 * az) * (1 << 24)).astype(np.int64)
    cp_v = np.round(np.cos(ph2) * (1 << 24)).astype(np.int64)
    sp_v = np.round(np.sin(ph2) * (1 << 24)).astype(np.int64)
    s3_v = np.round(s3 * (1 << 30)).astype(np.int64)

    rows = []
    for k in range(n):
        ca = int(ca_v[k]); sa = int(sa_v[k]); c2a = int(c2a_v[k]); s2a = int(s2a_v[k])
        cp = int(cp_v[k]); sp = int(sp_v[k]); s3i = int(s3_v[k])
        rf = float(ref_f[k])
        if np.isfinite(rf):
            ref_v = 1
            ref_df = max(-8388607, min(8388607, int(round((rf - 50.0) * 65536.0))))
        else:
            ref_v = 0; ref_df = 0

        xv = [
            1 << 24, ca, sa, c2a, s2a,
            mul_q24(ca, cp), mul_q24(ca, sp), mul_q24(sa, cp), mul_q24(sa, sp),
        ]
        acc0 = sum(mul_q24(xv[i], w_s3_50[i]) for i in range(5))
        acc1 = sum(mul_q24(xv[i], w_s3_slope[i]) for i in range(5))
        res_cur = s3i - acc0
        slope_cur = acc1

        mid_r = 0 if cnt408 < HALF_W else h2_res[ptr204]
        mid_s = 0 if cnt408 < HALF_W else h2_slp[ptr204]
        old_r = 0 if cnt408 < IQ_WIDTH else h1_res[ptr204]
        old_s = 0 if cnt408 < IQ_WIDTH else h1_slp[ptr204]
        h2_res[ptr204] = res_cur; h2_slp[ptr204] = slope_cur
        h1_res[ptr204] = mid_r;   h1_slp[ptr204] = mid_s
        num_h2 = num_h2 + res_cur - mid_r
        den_h2 = den_h2 + slope_cur - mid_s
        num_h1 = num_h1 + mid_r - old_r
        den_h1 = den_h1 + mid_s - old_s
        if cnt408 < IQ_WIDTH:
            cnt408 += 1
        ptr204 = 0 if ptr204 == HALF_W - 1 else ptr204 + 1

        if lin_trend_en:
            eff_num = 3 * num_h2 - num_h1
            eff_den = 3 * den_h2 - den_h1
        else:
            eff_num = num_h2 + num_h1
            eff_den = den_h2 + den_h1

        abs_den = abs(eff_den)
        if cnt408 == IQ_WIDTH and abs_den >= thr_lo:
            df_iq = sdiv_trunc(eff_num << 16, abs_den) if eff_den > 0 else sdiv_trunc(-(eff_num << 16), abs_den)
            iq_valid = 1 if (-DF_BOUND <= df_iq <= DF_BOUND) else 0
        else:
            df_iq = 0; iq_valid = 0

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

        b0 = sum(mul_q24(xv[i], w_b0[i]) for i in range(9))
        b1 = sum(mul_q24(xv[i], w_b1[i]) for i in range(9))
        b2 = sum(mul_q24(xv[i], w_b2[i]) for i in range(9))
        b1_eff = b1 + ((held_df * b2 + (1 << 15)) >> 16)
        bias_q32 = b0 + ((held_df * b1_eff + (1 << 15)) >> 16)
        rows.append((k, ca, sa, c2a, s2a, cp, sp, s3i, ref_df, ref_v, held_df, ready, bias_q32, iq_valid, ref_use))
    return rows


def verify_soc_frames(frame_rows, cfg_lin):
    """独立整数逐帧复算 hrg_five_wa_top 的零 CORDIC Stokes 提取器 + hrg_obs_split_q24 + 因果角积分。"""
    HALF_W = 204; IQ_WIDTH = 408; GUARD_WIDTH = 816
    DF_BOUND = 393216; J_REF = 65536; INV_1700_Q32 = 2526451
    h2_r = [0]*HALF_W; h2_s = [0]*HALF_W; h1_r = [0]*HALF_W; h1_s = [0]*HALF_W
    val_ring = [0]*GUARD_WIDTH
    ptr204 = cnt408 = ptr816 = cnt816 = good816 = 0
    num_h2 = den_h2 = num_h1 = den_h1 = 0
    held_df = 0; bias_int_q40 = 0

    w_s3_50, w_s3_slope = cfg_lin["w_s3_50"], cfg_lin["w_s3_slope"]
    w_b0, w_b1, w_b2 = cfg_lin["w_b0"], cfg_lin["w_b1"], cfg_lin["w_b2"]
    thr_lo = cfg_lin["thr_lo"]; inv_thr = cfg_lin["inv_thr_lo_q40"]
    inv_pk = cfg_lin["inv_peak_den_q40"]; c_ratio = cfg_lin["c_iq_ratio_q16"]
    gate_q16 = cfg_lin["gate_q16"]

    mismatches = 0
    for row in frame_rows:
        ev, ix, iy, qx, qy, g_ca, g_sa, g_cp, g_sp, g_s3, g_held, g_ready, g_bias, ang_raw, g_corr = [int(x) for x in row]
        # 1. 因果校正角（先扣上一帧累计积分）
        exp_corr = ang_raw - (bias_int_q40 >> 16)
        # 2. 零 CORDIC 代数 Stokes 归一化
        ix2 = mul_q24(ix, ix); iy2 = mul_q24(iy, iy); qx2 = mul_q24(qx, qx); qy2 = mul_q24(qy, qy)
        ixiy = mul_q24(ix, iy); qxqy = mul_q24(qx, qy)
        ixqx = mul_q24(ix, qx); iyqy = mul_q24(iy, qy)
        ixqy = mul_q24(ix, qy); iyqx = mul_q24(iy, qx)
        sn = (ix2 + qx2) - (iy2 + qy2)
        sm = (ixiy + qxqy) << 1
        diq = (ix2 + iy2) - (qx2 + qy2)
        ciq = (ixqx + iyqy) << 1
        energy = ix2 + iy2 + qx2 + qy2
        s3num = (ixqy - iyqx) << 1
        ra = isqrt64(sn * sn + sm * sm)
        rp = isqrt64(diq * diq + ciq * ciq)
        ca = sdiv_trunc(sn << 24, ra) if ra else 0
        sa = sdiv_trunc(sm << 24, ra) if ra else 0
        cp = sdiv_trunc(diq << 24, rp) if rp else 0
        sp = sdiv_trunc(ciq << 24, rp) if rp else 0
        s3 = sdiv_trunc(s3num << 30, energy) if energy else 0
        c2a = mul_q24(ca, ca) - mul_q24(sa, sa)
        s2a = mul_q24(ca, sa) << 1

        # 3. hrg_obs_split_q24 (ref_df=0, ref_valid=1, lin_trend_en=1)
        xv = [1 << 24, ca, sa, c2a, s2a, mul_q24(ca, cp), mul_q24(ca, sp), mul_q24(sa, cp), mul_q24(sa, sp)]
        acc0 = sum(mul_q24(xv[i], w_s3_50[i]) for i in range(5))
        acc1 = sum(mul_q24(xv[i], w_s3_slope[i]) for i in range(5))
        res_cur = s3 - acc0; slope_cur = acc1
        mid_r = 0 if cnt408 < HALF_W else h2_r[ptr204]
        mid_s = 0 if cnt408 < HALF_W else h2_s[ptr204]
        old_r = 0 if cnt408 < IQ_WIDTH else h1_r[ptr204]
        old_s = 0 if cnt408 < IQ_WIDTH else h1_s[ptr204]
        h2_r[ptr204] = res_cur; h2_s[ptr204] = slope_cur
        h1_r[ptr204] = mid_r;   h1_s[ptr204] = mid_s
        num_h2 = num_h2 + res_cur - mid_r; den_h2 = den_h2 + slope_cur - mid_s
        num_h1 = num_h1 + mid_r - old_r;   den_h1 = den_h1 + mid_s - old_s
        if cnt408 < IQ_WIDTH: cnt408 += 1
        ptr204 = 0 if ptr204 == HALF_W - 1 else ptr204 + 1
        eff_num = 3 * num_h2 - num_h1; eff_den = 3 * den_h2 - den_h1
        abs_den = abs(eff_den)
        if cnt408 == IQ_WIDTH and abs_den >= thr_lo:
            df_iq = sdiv_trunc(eff_num << 16, abs_den) if eff_den > 0 else sdiv_trunc(-(eff_num << 16), abs_den)
            iq_v = 1 if (-DF_BOUND <= df_iq <= DF_BOUND) else 0
        else:
            df_iq = 0; iq_v = 0
        alpha = 0 if (not iq_v or abs_den <= thr_lo) else (4096 if abs_den >= 2 * thr_lo else min(4096, ((abs_den - thr_lo) * inv_thr) >> 28))
        snorm = 0 if not iq_v else min(4096, (abs_den * inv_pk) >> 28)
        j_iq = ((((alpha * ((snorm * snorm) >> 12)) >> 12) * c_ratio) >> 12) if iq_v else 0
        ref_use = 1 if ((not iq_v) or (abs(0 - df_iq) <= gate_q16)) else 0
        j_ref = J_REF if ref_use else 0
        j_tot = j_iq + j_ref
        df_fused = sdiv_trunc((j_iq * df_iq if iq_v else 0), j_tot) if j_tot > 0 else 0
        trusted = 1 if (j_tot > 0 and (-DF_BOUND <= df_fused <= DF_BOUND)) else 0
        if trusted: held_df = df_fused
        old_v = 0 if cnt816 < GUARD_WIDTH else val_ring[ptr816]
        val_ring[ptr816] = trusted; good816 = good816 + trusted - old_v
        if cnt816 < GUARD_WIDTH: cnt816 += 1
        ptr816 = 0 if ptr816 == GUARD_WIDTH - 1 else ptr816 + 1
        ready = 1 if good816 == GUARD_WIDTH else 0
        b0 = sum(mul_q24(xv[i], w_b0[i]) for i in range(9))
        b1 = sum(mul_q24(xv[i], w_b1[i]) for i in range(9))
        b2 = sum(mul_q24(xv[i], w_b2[i]) for i in range(9))
        b1_eff = b1 + ((held_df * b2 + (1 << 15)) >> 16)
        bias_q32 = b0 + ((held_df * b1_eff + (1 << 15)) >> 16)
        bias_int_q40 += (bias_q32 * INV_1700_Q32 + (1 << 23)) >> 24

        got = (g_ca, g_sa, g_cp, g_sp, g_s3, g_held, g_ready, g_bias, g_corr)
        exp = (ca, sa, cp, sp, s3, held_df, ready, bias_q32, exp_corr)
        if got != exp:
            if mismatches < 5:
                print(f"SOC_MISMATCH ev={ev} got={got} exp={exp}")
            mismatches += 1
    return mismatches


def main():
    cal = json.loads((P74_DIR / "timing74_fit.json").read_text(encoding="utf-8"))
    cfg_box = r74.quantize_cfg(cal, gate_mHz=1.2)
    cfg_lin = r74.quantize_cfg(cal, gate_mHz=1.2)
    # 线性趋势模式先验方差为箱式的 5 倍，故 c_iq_ratio_q16 按 1/5 缩放，addr=42 置 1
    cfg_lin["c_iq_ratio_q16"] = int(round(cfg_box["c_iq_ratio_q16"] / 5.0))
    cfg_lin["regs"][40] = cfg_lin["c_iq_ratio_q16"]

    work = Path(tempfile.mkdtemp(prefix="hrg_wa75_"))
    try:
        def run_cmd(cmd, cwd=work):
            p = subprocess.run(cmd, cwd=str(cwd), capture_output=True, text=True, errors="replace", check=False)
            log = p.stdout + p.stderr
            if p.returncode != 0 or "Fatal:" in log or "ERROR:" in log:
                print(log[-3000:])
                raise RuntimeError(f"Failed ({p.returncode}): {cmd}")
            return log

        for name in ("hrg_five_math.vh", "hrg_five_analog_plant.sv", "hrg_dac_def12_q12.v",
                     "hrg_def12_drive.v", "hrg_five_digital.v", "hrg_obs_split_q24.v", "hrg_five_wa_top.v"):
            shutil.copy2(RTL_DIR / name, work / name)
        shutil.copy2(P74_DIR / "tb_hrg_obs_split_q24.sv", work / "tb_hrg_obs_split_q24.sv")
        shutil.copy2(HERE / "tb_wa_top75.sv", work / "tb_wa_top75.sv")
        shutil.copy2(HERE / "synth_wa_top75.tcl", work / "synth_wa_top75.tcl")

        # === Step A: 回归验证 hrg_obs_split_q24.v v3 的双模式 (lin_trend_en=0 兼容 #74 & lin_trend_en=1 线性趋势) ===
        run_cmd([str(VIVADO_BIN / "xvlog.bat"), "--sv", "hrg_obs_split_q24.v", "tb_hrg_obs_split_q24.sv"])
        run_cmd([str(VIVADO_BIN / "xelab.bat"), "tb_hrg_obs_split_q24", "-s", "sim_obs75"])
        scenarios = [
            (0, "obs_36p5625_55mHz_clean", 1, 36.5625, 55, 0, "clean"),
            (1, "blind_9p375_55mHz_clean", 4, 9.375,   55, 0, "clean"),
            (2, "obs_36p5625_55mHz_drop",  1, 36.5625, 55, 0, "drop"),
            (3, "obs_36p5625_55mHz_stealth5mrad", 1, 36.5625, 55, 0, "stealth_5mrad"),
        ]
        obs_modes = {}
        for mode_name, lin_en, cfg_cur in [("boxcar_compat_74", 0, cfg_box), ("linear_trend_75", 1, cfg_lin)]:
            with (work / "rtl74_cfg.txt").open("w", encoding="utf-8", newline="\n") as fc:
                for idx, val in enumerate(cfg_cur["regs"]):
                    fc.write(f"{idx} {val}\n")
                if lin_en:
                    fc.write("42 1\n")
            with (work / "rtl74_vec.txt").open("w", encoding="utf-8", newline="\n") as fv:
                for sc_id, _, b, ang, sp, pol, fault in scenarios:
                    meta = json.loads((P74_DIR / f"timing74_b{b}.json").read_text(encoding="utf-8"))
                    j = next(i for i, r in enumerate(meta["rows"])
                             if r["angle"] == ang and r["split"] == sp and r["polarity"] == pol)
                    sigs = np.fromfile(P74_DIR / f"timing74_b{b}.bin", dtype="<f8").reshape(len(meta["rows"]), 3, 20400)
                    az, s3, ph2 = sigs[j]
                    truth = np.full(20400, 50.0); truth[8500:] = float(sp)
                    idx_r, vals_r = split74.phase_sensor(truth, 740007 + 100 * meta["panel"] + meta["seed_index"])
                    ref_f = split74.from_reference(20400, idx_r, split74.inject_ref_fault(vals_r, fault, k_idx=20))
                    rows = run_obs_golden_v3(az, s3, ph2, ref_f, cfg_cur, lin_en)
                    for row in rows:
                        fv.write(f"{sc_id} " + " ".join(str(x) for x in row) + "\n")
            print(f"Running xsim on hrg_obs_split_q24.v ({mode_name}, 81,600 frames)...")
            log = run_cmd([str(VIVADO_BIN / "xsim.bat"), "sim_obs75", "-R"])
            m = re.search(r"RTL74_SUMMARY frames=(\d+) held_err=(\d+) ready_err=(\d+) bias_err=(\d+) dbg_err=(\d+) max_cycles=(\d+)", log)
            assert m and "RTL74_PASS" in log, log[-1000:]
            obs_modes[mode_name] = dict(
                frames=int(m.group(1)), held_err=int(m.group(2)), ready_err=int(m.group(3)),
                bias_err=int(m.group(4)), dbg_err=int(m.group(5)), max_cycles=int(m.group(6)), passed=True,
            )
            print("  ->", obs_modes[mode_name])

        # === Step B: 导出 tdm_shared.plant/cfg 并运行 hrg_five_wa_top 实时 26 状态闭环 xsim ===
        print("Exporting 26-state tdm_shared.plant/cfg for live closed-loop xsim...")
        vec_dir = work / "vec75"
        vec_dir.mkdir()
        run_cmd([
            str(MATLAB_EXE), "-batch",
            f"addpath('{ROOT / 'HRG_WA_simulink/piezo_v10/five_electrode_20261110'}'); "
            f"five_rtl_vectors('{vec_dir}', 0.006, string('tdm_shared'))",
        ])
        shutil.copy2(vec_dir / "tdm_shared.plant", work / "tdm_shared.plant")
        shutil.copy2(vec_dir / "tdm_shared.cfg", work / "tdm_shared.cfg")

        ctl71 = json.loads((P71_DIR / "rtl_cfg_q12.json").read_text(encoding="utf-8-sig"))
        scalars = [int(v) for key in ("gamma_rise_q12", "gamma_fall_q12", "ginv_rise_q12", "ginv_fall_q12", "glitch_q12")
                   for v in ctl71[key]]
        taps = np.asarray(json.loads((P72_DIR / "timing72_probe1.json").read_text())["tap_q24"], dtype=int)
        shutil.copy2(P71_DIR / "rtl_lut_q12.txt", work / "rtl_lut_q12.txt")
        np.savetxt(work / "taps.txt", taps, fmt="%d")
        (work / "dynamic.txt").write_text(" ".join(map(str, scalars)) + "\n", encoding="ascii")
        with (work / "obs75_cfg.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg_lin["regs"]):
                fc.write(f"{idx} {val}\n")
            fc.write("42 1\n")

        print("Running live 26-state SV closed-loop xsim on hrg_five_wa_top (160,000 clocks = 50 TDM frames)...")
        run_cmd([str(VIVADO_BIN / "xvlog.bat"), "hrg_dac_def12_q12.v", "hrg_def12_drive.v",
                 "hrg_five_digital.v", "hrg_obs_split_q24.v", "hrg_five_wa_top.v"])
        run_cmd([str(VIVADO_BIN / "xvlog.bat"), "--sv", "hrg_five_analog_plant.sv", "tb_wa_top75.sv"])
        run_cmd([str(VIVADO_BIN / "xelab.bat"), "tb_wa_top75", "-timescale", "1ns/1ps", "-s", "sim_soc75"])
        soc_log = run_cmd([str(VIVADO_BIN / "xsim.bat"), "sim_soc75", "-R"])
        ms = re.search(r"WA_TOP75_PASS ticks=(\d+) core_events=(\d+) out_events=(\d+)", soc_log)
        assert ms, soc_log[-1200:]
        print("  ->", ms.group(0))

        # 校验前 10 帧 8,000 驱动拍 (DEF12 + 跨帧末码) 与全部 50 帧 Stokes+观测+因果校正角零差!
        sys.path.insert(0, str(P72_DIR))
        import run_drive72 as r72  # noqa: E402
        drv_trace = np.loadtxt(work / "soc_drive_trace.txt", dtype=np.int64)
        drv_scores = r72.verify(drv_trace, np.loadtxt(work / "rtl_lut_q12.txt", dtype=int), taps, scalars)
        frm_trace = np.loadtxt(work / "soc_frame_trace.txt", dtype=np.int64)
        if frm_trace.ndim == 1:
            frm_trace = frm_trace[None, :]
        frm_mismatches = verify_soc_frames(frm_trace, cfg_lin)
        assert frm_mismatches == 0, f"SoC frame mismatches: {frm_mismatches}"
        print(f"  SoC closed-loop verified: 8,000 drive ticks (0 err) + {len(frm_trace)} frames Stokes/Obs/AngleCorr (0 err)!")

        # === Step C: Artix-7 xc7a100tcsg324-1 独立观测核 v3 综合 + 整机综合 ===
        print("Running Vivado 2025.1 Artix-7 standalone synthesis of hrg_obs_split_q24 v3...")
        shutil.copy2(P74_DIR / "synth_obs74.tcl", work / "synth_obs74.tcl")
        run_cmd([
            str(VIVADO_BIN / "vivado.bat"), "-mode", "batch",
            "-nojournal", "-nolog",
            "-source", "synth_obs74.tcl", "-tclargs", str(work), str(work),
        ])
        ou_txt = (work / "obs74_util.rpt").read_text(encoding="utf-8", errors="ignore")
        ot_txt = (work / "obs74_timing.rpt").read_text(encoding="utf-8", errors="ignore")

        def grab_from(txt, label):
            mm = re.search(rf"\|\s*{re.escape(label)}\s*\|\s*(\d+)\s*\|", txt)
            return int(mm.group(1)) if mm else None

        ow_m = re.search(r"Design Timing Summary.*?WNS\(ns\).*?\n\s*-+.*?\n\s*([+-]?\d+\.\d+)", ot_txt, re.S)
        obs_standalone_synth = dict(
            part="xc7a100tcsg324-1",
            clock_period_ns=183.824,
            slice_luts=grab_from(ou_txt, "Slice LUTs*"),
            lut_as_logic=grab_from(ou_txt, "LUT as Logic"),
            lut_as_memory=grab_from(ou_txt, "LUT as Memory"),
            slice_registers=grab_from(ou_txt, "Slice Registers"),
            block_ram_tile=grab_from(ou_txt, "Block RAM Tile"),
            dsps=grab_from(ou_txt, "DSPs"),
            wns_ns=float(ow_m.group(1)) if ow_m else None,
        )
        print("Obs v3 Standalone Artix-7 Synth:", json.dumps(obs_standalone_synth))

        print("Running Vivado 2025.1 Artix-7 full-chip synthesis of hrg_five_wa_top...")
        run_cmd([
            str(VIVADO_BIN / "vivado.bat"), "-mode", "batch",
            "-nojournal", "-nolog",
            "-source", "synth_wa_top75.tcl", "-tclargs", str(work), str(work),
        ])
        util_txt = (work / "wa_top75_util.rpt").read_text(encoding="utf-8", errors="ignore")
        hier_txt = (work / "wa_top75_hier.rpt").read_text(encoding="utf-8", errors="ignore")
        tim_txt = (work / "wa_top75_timing.rpt").read_text(encoding="utf-8", errors="ignore")

        def grab_u(label):
            return grab_from(util_txt, label)

        wns_m = re.search(r"Design Timing Summary.*?WNS\(ns\).*?\n\s*-+.*?\n\s*([+-]?\d+\.\d+)", tim_txt, re.S)

        # 解析分层模块资源 (hrg_five_wa_top, u_core, u_obs, g_def12.drive)
        hier_rows = {}
        for line in hier_txt.splitlines():
            parts = [p.strip() for p in line.split("|")]
            if len(parts) >= 9 and parts[1] in ("hrg_five_wa_top", "u_core", "u_obs", "drive", "ef"):
                hier_rows[parts[1]] = dict(
                    module=parts[2],
                    total_luts=int(parts[3]), logic_luts=int(parts[4]), lutram=int(parts[5]),
                    ffs=int(parts[7]), ramb36=int(parts[8]), ramb18=int(parts[9]) if len(parts) > 9 else 0,
                    dsps=int(parts[10]) if len(parts) > 10 else 0,
                )

        synth_res = dict(
            part="xc7a100tcsg324-1",
            clock_period_ns=183.824,
            slice_luts=grab_u("Slice LUTs*"),
            lut_as_logic=grab_u("LUT as Logic"),
            lut_as_memory=grab_u("LUT as Memory"),
            slice_registers=grab_u("Slice Registers"),
            block_ram_tile=grab_u("Block RAM Tile"),
            dsps=grab_u("DSPs"),
            wns_ns=float(wns_m.group(1)) if wns_m else None,
            hierarchy=hier_rows,
        )
        print("Full-Chip Artix-7 Synth:", json.dumps(synth_res, indent=2))

        out = dict(
            top_module="hrg_five_wa_top.v",
            obs_v3_dual_mode=obs_modes,
            soc_closed_loop=dict(
                ticks=int(ms.group(1)),
                core_events=int(ms.group(2)),
                out_events=int(ms.group(3)),
                drive_ticks_verified=8000,
                drive_axes=drv_scores,
                soc_frame_mismatches=frm_mismatches,
                passed=True,
            ),
            obs_v3_standalone_synthesis=obs_standalone_synth,
            full_chip_synthesis=synth_res,
            passed=True,
        )
        (HERE / "timing75_soc_rtl_score.json").write_text(
            json.dumps(out, allow_nan=False, indent=2) + "\n", encoding="utf-8", newline="\n"
        )
        print("RUN_WA_TOP75_RTL_ALL_PASS")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
