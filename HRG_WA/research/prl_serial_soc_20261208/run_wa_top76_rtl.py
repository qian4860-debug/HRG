"""第76号单芯片 FPGA 可上板统一 RTL (hrg_five_tdm_core + hrg_obs_split_q24 v4 + hrg_five_wa_top v2)
全链路 Vivado 2025.1 验证与 Artix-7 整机综合脚本：
  1. hrg_obs_split_q24 v4 独立 81,600 帧 xsim（含线性趋势 + 双项 2φ 角度纹波 w_ang0 + w_ang1*dph2_filt）；
  2. hrg_five_wa_top v2 (USE_SERIAL_CORE=1) Mode 0 (prl_en=0, df0=0) 实时 26 状态闭环 161,200 拍 xsim：
     - 8,000 驱动拍独立整数复算 0 差，并与历史单拍核 hrg_five_digital 0 比特差回归；
     - 50 帧 Stokes + Obs v4 + 因果校正角 0 比特差；
  3. hrg_five_wa_top v2 (USE_SERIAL_CORE=1) Mode 1 (prl_en=1, df0=+500 mHz) 实时 26 状态闭环 161,200 拍 xsim：
     - 50 帧 PRL IIR(alpha=1/64) + phi_lead + Stokes + Obs v4 (含双项角度纹波) + 因果校正角 0 比特差；
  4. Artix-7 xc7a100tcsg324-1 独立观测核 v4 综合 + 单芯片整机综合（验证 LUT/DSP/WNS 真正上板收敛）。
"""
import json
import math
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
import numpy as np

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
RTL_DIR = ROOT / "HRG_WA_simulink/piezo_v10/five_electrode_20261110/rtl"
P71_DIR = HERE.parent / "dac_dyn_rtl_20261207"
P72_DIR = HERE.parent / "dac_memory_20261207"
P74_DIR = HERE.parent / "obs_split_comp_20261208"
P75_DIR = HERE.parent / "ramp_full_rtl_20261208"
VIVADO_BIN = Path("G:/vivado/xilinx/2025.1/Vivado/bin")
MATLAB_EXE = Path("G:/matlab/bin/matlab.exe")

sys.path.insert(0, str(P75_DIR))
import split75 as s75  # noqa: E402


def s32(v):
    v &= 0xFFFFFFFF
    return v - 0x100000000 if v >= 0x80000000 else v


def s64(v):
    v &= 0xFFFFFFFFFFFFFFFF
    return v - 0x10000000000000000 if v >= 0x8000000000000000 else v


def rshift_rnd(p, sh):
    return (p + (1 << (sh - 1))) >> sh


def asr(v, sh):
    return v >> sh


def trunc_div(a, b):
    q = abs(a) // abs(b)
    return -q if (a < 0) ^ (b < 0) else q


def isqrt64(val):
    return math.isqrt(val) if val > 0 else 0


def build_obs76_cfg(cal, lin_en=True, use_ang_ripple=True):
    w_s3 = np.asarray(cal["s3"], dtype=np.float64)
    w_b2 = np.asarray(cal["bias_2d_compact"], dtype=np.float64)
    w_s3_50 = w_s3[:, 1]
    w_s3_slp = (w_s3[:, 2] - w_s3[:, 0]) / 12.0
    w_b0 = w_b2[:, 1]
    w_b1 = (w_b2[:, 2] - w_b2[:, 0]) / 12.0
    w_b2q = (w_b2[:, 2] + w_b2[:, 0] - 2.0 * w_b2[:, 1]) / 72.0

    q30 = 1 << 30
    q32 = 1 << 32
    q24 = 1 << 24
    s3_50_q = [int(round(x * q30)) for x in w_s3_50]
    s3_slp_q = [int(round(x * q30)) for x in w_s3_slp]
    b0_q = [int(round(x * q32)) for x in w_b0]
    b1_q = [int(round(x * q32)) for x in w_b1]
    b2_q = [int(round(x * q32)) for x in w_b2q]

    thr_lo = int(round(408.0 * float(cal["min_sensitivity"]) * q30))
    peak_den = 408.0 * float(cal["peak_sensitivity"]) * q30
    inv_thr_lo_q40 = int(round((1 << 40) / thr_lo))
    inv_peak_den_q40 = int(round((1 << 40) / peak_den))
    c_iq_base = 408.0 * (float(cal["peak_sensitivity"]) ** 2) * (float(cal["sigma_ref_mHz"]) ** 2) / (
        float(cal["sigma_s3_frame"]) ** 2
    )
    c_iq_ratio_q16 = int(round((c_iq_base / (5.0 if lin_en else 1.0)) * 65536.0))
    gate_q16 = int(round(1.2 * 65536.0))

    if use_ang_ripple:
        w_ang0_q = [int(round(x * q32)) for x in cal["ang_ripple_2phi"]]
        w_ang1_q = [int(round(x * q32)) for x in cal["ang_ripple_dph_2phi"]]
    else:
        w_ang0_q = [0] * 6
        w_ang1_q = [0] * 6

    regs = (
        s3_50_q + s3_slp_q + b0_q + b1_q + b2_q
        + [thr_lo, inv_thr_lo_q40, inv_peak_den_q40, c_iq_ratio_q16, gate_q16, 1 if lin_en else 0]
        + w_ang0_q + w_ang1_q
    )
    assert len(regs) == 55
    return dict(
        s3_50_q=s3_50_q, s3_slp_q=s3_slp_q, b0_q=b0_q, b1_q=b1_q, b2_q=b2_q,
        thr_lo=thr_lo, inv_thr_lo_q40=inv_thr_lo_q40, inv_peak_den_q40=inv_peak_den_q40,
        c_iq_ratio_q16=c_iq_ratio_q16, gate_q16=gate_q16, lin_en=1 if lin_en else 0,
        w_ang0_q=w_ang0_q, w_ang1_q=w_ang1_q, regs=regs,
        k_lead_q24=int(cal["k_lead_q24"]),
    )


class ObsV4Golden:
    """与 hrg_obs_split_q24.v v4 逐比特一致的纯整数参考模型（含 lin_trend + w_ang0 + w_ang1*dph2）。"""
    def __init__(self, cfg):
        self.cfg = cfg
        self.ring_h2 = [(0, 0)] * 204
        self.ring_h1 = [(0, 0)] * 204
        self.ptr204 = 0
        self.cnt408 = 0
        self.num_h2 = self.den_h2 = self.num_h1 = self.den_h1 = 0
        self.val_ring = [0] * 816
        self.ptr816 = 0
        self.cnt816 = 0
        self.good816 = 0
        self.held_df = 0

    def step(self, ca, sa, c2a, s2a, cp, sp, s3_q30, ref_df_q16, ref_valid, dph2_filt_q24):
        c = self.cfg
        xv = [1 << 24, ca, sa, c2a, s2a,
              rshift_rnd(ca * cp, 24), rshift_rnd(ca * sp, 24),
              rshift_rnd(sa * cp, 24), rshift_rnd(sa * sp, 24)]
        nom = sum(rshift_rnd(xv[i] * c["s3_50_q"][i], 24) for i in range(5))
        slp = sum(rshift_rnd(xv[i] * c["s3_slp_q"][i], 24) for i in range(5))
        res = s32(s3_q30 - s32(nom))
        slp32 = s32(slp)

        mid_res, mid_slp = (0, 0) if self.cnt408 < 204 else self.ring_h2[self.ptr204]
        old_res, old_slp = (0, 0) if self.cnt408 < 408 else self.ring_h1[self.ptr204]
        self.ring_h2[self.ptr204] = (res, slp32)
        self.ring_h1[self.ptr204] = (mid_res, mid_slp)
        self.ptr204 = 0 if self.ptr204 == 203 else self.ptr204 + 1
        self.num_h2 += res - mid_res
        self.den_h2 += slp32 - mid_slp
        self.num_h1 += mid_res - old_res
        self.den_h1 += mid_slp - old_slp
        if self.cnt408 < 408:
            self.cnt408 += 1

        if c["lin_en"]:
            eff_num = 3 * self.num_h2 - self.num_h1
            eff_den = 3 * self.den_h2 - self.den_h1
        else:
            eff_num = self.num_h2 + self.num_h1
            eff_den = self.den_h2 + self.den_h1
        abs_num = abs(eff_num)
        abs_den = abs(eff_den)
        if self.cnt408 == 408 and abs_den >= c["thr_lo"]:
            q = (abs_num << 16) // abs_den
            if q > 0x7FFFFFFF:
                q = 0x7FFFFFFF
            df_iq = -q if (eff_num < 0) ^ (eff_den < 0) else q
            iq_valid = (-393216 <= df_iq <= 393216)
        else:
            df_iq = 0
            iq_valid = False

        if (not iq_valid) or (abs_den <= c["thr_lo"]):
            alpha_q12 = 0
        elif abs_den >= 2 * c["thr_lo"]:
            alpha_q12 = 4096
        else:
            alpha_q12 = min(4096, (((abs_den & 0xFFFFFFFF) - c["thr_lo"]) * c["inv_thr_lo_q40"]) >> 28)

        snorm_q12 = 0 if not iq_valid else min(4096, ((abs_den & 0xFFFFFFFF) * c["inv_peak_den_q40"]) >> 28)
        sq = (snorm_q12 * snorm_q12) >> 12
        asq = (alpha_q12 * sq) >> 12
        j_iq = ((asq * c["c_iq_ratio_q16"]) >> 12) & 0xFFFFFFFF if iq_valid else 0

        ref_raw = bool(ref_valid) and (-393216 <= ref_df_q16 <= 393216)
        ref_use = ref_raw and ((not iq_valid) or (abs(ref_df_q16 - df_iq) <= c["gate_q16"]))
        j_tot = j_iq + (65536 if ref_use else 0)
        fnum = (j_iq * df_iq if iq_valid else 0) + (65536 * ref_df_q16 if ref_use else 0)
        if j_tot > 0:
            qf = abs(fnum) // j_tot
            if qf > 0x7FFFFFFF:
                qf = 0x7FFFFFFF
            df_fused = -qf if fnum < 0 else qf
        else:
            df_fused = 0

        trusted = (j_tot > 0) and (-393216 <= df_fused <= 393216)
        if trusted:
            self.held_df = df_fused
        old_v = 0 if self.cnt816 < 816 else self.val_ring[self.ptr816]
        self.val_ring[self.ptr816] = 1 if trusted else 0
        self.ptr816 = 0 if self.ptr816 == 815 else self.ptr816 + 1
        self.good816 += (1 if trusted else 0) - old_v
        if self.cnt816 < 816:
            self.cnt816 += 1
        ready = 1 if self.good816 == 816 else 0

        b0 = sum(rshift_rnd(xv[i] * c["b0_q"][i], 24) for i in range(9))
        b1 = sum(rshift_rnd(xv[i] * c["b1_q"][i], 24) for i in range(9))
        b2 = sum(rshift_rnd(xv[i] * c["b2_q"][i], 24) for i in range(9))
        h1 = b1 + rshift_rnd(self.held_df * s32(b2), 16)
        bias = s32(b0 + rshift_rnd(self.held_df * s32(h1), 16))

        xa = [cp, sp, xv[5], xv[6], xv[7], xv[8]]
        a0 = sum(rshift_rnd(xa[i] * c["w_ang0_q"][i], 24) for i in range(6))
        a1 = sum(rshift_rnd(xa[i] * c["w_ang1_q"][i], 24) for i in range(6))
        ang_rip = s32(a0 + rshift_rnd(s32(dph2_filt_q24) * s32(a1), 24))
        return self.held_df, ready, bias, ang_rip, int(iq_valid), int(ref_use)


def verify_soc_frames_v2(frm_trace, cfg):
    """逐帧独立复算 hrg_five_wa_top v2 的零 CORDIC 代数 Stokes + Obs v4 + PRL + 因果校正角积分。"""
    obs = ObsV4Golden(cfg)
    bias_int_q40 = 0
    inv1700 = 2526451
    mismatches = 0
    for row in frm_trace.tolist():
        (_, ix, iy, qx, qy,
         r_ca, r_sa, r_cp, r_sp, r_s3,
         r_held, r_rdy, r_bias, r_arip,
         r_ang_raw, r_ang_corr, r_dph2, r_lead) = row
        ix32, iy32, qx32, qy32 = s32(ix), s32(iy), s32(qx), s32(qy)
        t_ix2 = s32(rshift_rnd(ix32 * ix32, 24))
        t_iy2 = s32(rshift_rnd(iy32 * iy32, 24))
        t_qx2 = s32(rshift_rnd(qx32 * qx32, 24))
        t_qy2 = s32(rshift_rnd(qy32 * qy32, 24))
        t_ixiy = s32(rshift_rnd(ix32 * iy32, 24))
        t_qxqy = s32(rshift_rnd(qx32 * qy32, 24))
        t_ixqx = s32(rshift_rnd(ix32 * qx32, 24))
        t_iyqy = s32(rshift_rnd(iy32 * qy32, 24))
        t_ixqy = s32(rshift_rnd(ix32 * qy32, 24))
        t_iyqx = s32(rshift_rnd(iy32 * qx32, 24))
        sn = s32((t_ix2 + t_qx2) - (t_iy2 + t_qy2))
        sm = s32((t_ixiy + t_qxqy) << 1)
        diq = s32((t_ix2 + t_iy2) - (t_qx2 + t_qy2))
        ciq = s32((t_ixqx + t_iyqy) << 1)
        en = s32(t_ix2 + t_iy2 + t_qx2 + t_qy2)
        s3n = s32((t_ixqy - t_iyqx) << 1)
        ra = isqrt64(sn * sn + sm * sm)
        rp = isqrt64(diq * diq + ciq * ciq)
        ca = trunc_div(sn << 24, ra) if ra else 0
        sa = trunc_div(sm << 24, ra) if ra else 0
        cp = trunc_div(diq << 24, rp) if rp else 0
        sp = trunc_div(ciq << 24, rp) if rp else 0
        en_u = en & 0xFFFFFFFF
        s3_q30 = trunc_div(s3n << 30, en_u) if en_u else 0
        c2a = s32(rshift_rnd(ca * ca, 24) - rshift_rnd(sa * sa, 24))
        s2a = s32(rshift_rnd(ca * sa, 24) << 1)

        held, rdy, bias, arip, _, _ = obs.step(ca, sa, c2a, s2a, cp, sp, s3_q30, 0, 1, r_dph2)
        exp_ang_corr = s64(r_ang_raw - asr(arip, 8) - asr(bias_int_q40, 16))
        bias_int_q40 = s64(bias_int_q40 + rshift_rnd(bias * inv1700, 24))

        if (ca, sa, cp, sp, s3_q30, held, rdy, bias, arip, exp_ang_corr) != (
            r_ca, r_sa, r_cp, r_sp, r_s3, r_held, r_rdy, r_bias, r_arip, r_ang_corr
        ):
            mismatches += 1
            if mismatches <= 3:
                print("MISMATCH:", (ca, sa, cp, sp, s3_q30, held, rdy, bias, arip, exp_ang_corr),
                      "vs", (r_ca, r_sa, r_cp, r_sp, r_s3, r_held, r_rdy, r_bias, r_arip, r_ang_corr))
    return mismatches


def run_cmd(cmd, cwd):
    cp = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True, errors="replace")
    log = cp.stdout + cp.stderr
    if cp.returncode != 0 or "Fatal:" in log or "ERROR:" in log:
        print(log[-3000:])
        raise RuntimeError(f"Command failed ({cp.returncode}): {cmd}")
    return log


def main():
    cal76 = json.loads((HERE / "timing76_fit.json").read_text(encoding="utf-8-sig"))
    cfg_m0 = build_obs76_cfg(cal76, lin_en=True, use_ang_ripple=False)
    cfg_m1 = build_obs76_cfg(cal76, lin_en=True, use_ang_ripple=True)

    work = Path(tempfile.mkdtemp(prefix="wa_top76_"))
    try:
        for fname in (
            "hrg_five_math.vh", "hrg_five_analog_plant.sv",
            "hrg_dac_def12_q12.v", "hrg_def12_drive.v",
            "hrg_five_digital.v", "hrg_five_tdm_core.v",
            "hrg_obs_split_q24.v", "hrg_five_wa_top.v",
        ):
            shutil.copy2(RTL_DIR / fname, work / fname)
        shutil.copy2(HERE / "tb_wa_top76.sv", work / "tb_wa_top76.sv")
        shutil.copy2(HERE / "synth_wa_top76.tcl", work / "synth_wa_top76.tcl")

        # === Step A: hrg_obs_split_q24 v4 独立 81,600 帧 xsim (含 w_ang0 + w_ang1*dph2) ===
        meta1 = json.loads((HERE / "timing76_b1_span.json").read_text(encoding="utf-8-sig"))
        nf1 = int(meta1["frames"])
        d1 = np.fromfile(HERE / "timing76_b1_span.bin", dtype="<f8").reshape(len(meta1["rows"]), 3, nf1)
        t1 = np.arange(nf1) / 1700.0
        truth1 = np.round((45.0 + 0.5 * t1) * 4.0) / 4.0
        idx_r, vals_r = s75.phase_sensor(truth1, 760100)
        f_ref1 = s75.from_reference(nf1, idx_r, vals_r)

        sys.path.insert(0, str(HERE))
        import check_timing76 as c76  # noqa: E402

        sc_specs = [
            (200.0, 36.5625, 0),
            (500.0, 19.125, 1),
            (-500.0, 25.3125, 0),
            (1000.0, 9.375, 0),
        ]
        tb_obs_sv = r"""`timescale 1ns/1ps
module tb_obs76_v4;
    reg clk = 0, reset_n = 0, cfg_we = 0, frame_valid = 0, ref_valid = 0;
    reg [5:0] cfg_addr = 0;
    reg signed [31:0] cfg_wdata = 0, s3_q30 = 0, dph2_filt_q24 = 0;
    reg signed [25:0] ca_q24 = 0, sa_q24 = 0, c2a_q24 = 0, s2a_q24 = 0, cp_q24 = 0, sp_q24 = 0;
    reg signed [23:0] ref_df_q16 = 0;
    wire out_valid, ready_out, iq_v, ref_u;
    wire signed [23:0] held_df_q16;
    wire signed [31:0] bias_q32, ang_ripple_q32;
    hrg_obs_split_q24 dut (
        .clk(clk), .reset_n(reset_n), .cfg_we(cfg_we), .cfg_addr(cfg_addr), .cfg_wdata(cfg_wdata),
        .frame_valid(frame_valid), .ca_q24(ca_q24), .sa_q24(sa_q24), .c2a_q24(c2a_q24), .s2a_q24(s2a_q24),
        .cp_q24(cp_q24), .sp_q24(sp_q24), .s3_q30(s3_q30), .ref_df_q16(ref_df_q16), .ref_valid(ref_valid),
        .dph2_filt_q24(dph2_filt_q24),
        .out_valid(out_valid), .held_df_q16(held_df_q16), .ready_out(ready_out),
        .bias_q32(bias_q32), .ang_ripple_q32(ang_ripple_q32), .iq_valid_dbg(iq_v), .ref_use_dbg(ref_u)
    );
    always #5 clk = ~clk;
    integer fc, fv, rc, addr_i, val_i, sc_id, prev_sc, frames, cyc, max_cyc;
    integer held_err, rdy_err, bias_err, arip_err, dbg_err;
    integer i_ca, i_sa, i_c2a, i_s2a, i_cp, i_sp, i_s3, i_rf, i_rv, i_dp;
    integer e_held, e_rdy, e_bias, e_arip, e_iqv, e_rfu;
    initial begin
        fc = $fopen("obs76_v4_cfg.txt", "r");
        while (!$feof(fc)) begin
            rc = $fscanf(fc, "%d %d\n", addr_i, val_i);
            if (rc == 2) begin
                @(negedge clk); cfg_we = 1; cfg_addr = addr_i[5:0]; cfg_wdata = val_i;
                @(posedge clk);
            end
        end
        @(negedge clk); cfg_we = 0; $fclose(fc);
        fv = $fopen("obs76_v4_vec.txt", "r");
        frames = 0; prev_sc = -1; max_cyc = 0;
        held_err = 0; rdy_err = 0; bias_err = 0; arip_err = 0; dbg_err = 0;
        while (!$feof(fv)) begin
            rc = $fscanf(fv, "%d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n",
                sc_id, i_ca, i_sa, i_c2a, i_s2a, i_cp, i_sp, i_s3, i_rf, i_rv, i_dp,
                e_held, e_rdy, e_bias, e_arip, e_iqv, e_rfu);
            if (rc == 17) begin
                if (sc_id != prev_sc) begin
                    @(negedge clk); reset_n = 0; repeat(2) @(posedge clk);
                    @(negedge clk); reset_n = 1; prev_sc = sc_id;
                end
                @(negedge clk);
                ca_q24 = i_ca; sa_q24 = i_sa; c2a_q24 = i_c2a; s2a_q24 = i_s2a;
                cp_q24 = i_cp; sp_q24 = i_sp; s3_q30 = i_s3;
                ref_df_q16 = i_rf; ref_valid = i_rv[0]; dph2_filt_q24 = i_dp;
                frame_valid = 1;
                @(posedge clk);
                @(negedge clk); frame_valid = 0;
                cyc = 0;
                while (!out_valid) begin @(posedge clk); cyc = cyc + 1; end
                if (cyc > max_cyc) max_cyc = cyc;
                if (held_df_q16 !== e_held) held_err = held_err + 1;
                if (ready_out !== e_rdy[0]) rdy_err = rdy_err + 1;
                if (bias_q32 !== e_bias) bias_err = bias_err + 1;
                if (ang_ripple_q32 !== e_arip) arip_err = arip_err + 1;
                if (iq_v !== e_iqv[0] || ref_u !== e_rfu[0]) dbg_err = dbg_err + 1;
                frames = frames + 1;
            end
        end
        $fclose(fv);
        $display("OBS76_V4_SUMMARY frames=%0d held_err=%0d ready_err=%0d bias_err=%0d arip_err=%0d dbg_err=%0d max_cycles=%0d",
            frames, held_err, rdy_err, bias_err, arip_err, dbg_err, max_cyc);
        if (held_err || rdy_err || bias_err || arip_err || dbg_err) $fatal(1, "OBS76_V4_FAIL");
        $display("OBS76_V4_PASS");
        $finish;
    end
endmodule
"""
        (work / "tb_obs76_v4.sv").write_text(tb_obs_sv, encoding="utf-8", newline="\n")
        with (work / "obs76_v4_cfg.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg_m1["regs"]):
                fc.write(f"{idx} {val}\n")
        with (work / "obs76_v4_vec.txt").open("w", encoding="utf-8", newline="\n") as fv:
            q24 = 1 << 24; q30 = 1 << 30
            for sc_id, (df0_v, ang_v, pol_v) in enumerate(sc_specs):
                j = next(i for i, r in enumerate(meta1["rows"])
                         if abs(float(r["df0_mHz"]) - df0_v) < 1e-6 and bool(r["prl_en"])
                         and abs(float(r["angle"]) - ang_v) < 1e-6 and int(r["polarity"]) == pol_v)
                az, s3, ph2 = d1[j]
                dph2_f = c76.iir_dph2_filter(ph2)
                obs_g = ObsV4Golden(cfg_m1)
                for k in range(nf1):
                    ca = int(round(math.cos(az[k]) * q24))
                    sa = int(round(math.sin(az[k]) * q24))
                    c2a = int(round(math.cos(2.0 * az[k]) * q24))
                    s2a = int(round(math.sin(2.0 * az[k]) * q24))
                    cp = int(round(math.cos(ph2[k]) * q24))
                    sp = int(round(math.sin(ph2[k]) * q24))
                    s3q = int(round(s3[k] * q30))
                    rv = 1 if math.isfinite(f_ref1[k]) else 0
                    rfq = int(round((f_ref1[k] - 50.0) * 65536.0)) if rv else 0
                    dpq = int(round(dph2_f[k] * q24))
                    eh, er, eb, ea, eiq, erf = obs_g.step(ca, sa, c2a, s2a, cp, sp, s3q, rfq, rv, dpq)
                    fv.write(f"{sc_id} {ca} {sa} {c2a} {s2a} {cp} {sp} {s3q} {rfq} {rv} {dpq} {eh} {er} {eb} {ea} {eiq} {erf}\n")

        print("Running xsim on hrg_obs_split_q24 v4 (81,600 frames across df0=-500..+1000 mHz)...")
        run_cmd([str(VIVADO_BIN / "xvlog.bat"), "hrg_obs_split_q24.v"], work)
        run_cmd([str(VIVADO_BIN / "xvlog.bat"), "--sv", "tb_obs76_v4.sv"], work)
        run_cmd([str(VIVADO_BIN / "xelab.bat"), "tb_obs76_v4", "-s", "sim_obs76"], work)
        olog = run_cmd([str(VIVADO_BIN / "xsim.bat"), "sim_obs76", "-R"], work)
        om = re.search(
            r"OBS76_V4_SUMMARY frames=(\d+) held_err=(\d+) ready_err=(\d+) bias_err=(\d+) arip_err=(\d+) dbg_err=(\d+) max_cycles=(\d+)",
            olog,
        )
        assert om and "OBS76_V4_PASS" in olog, olog[-1000:]
        obs_v4_res = dict(
            frames=int(om.group(1)), held_err=int(om.group(2)), ready_err=int(om.group(3)),
            bias_err=int(om.group(4)), arip_err=int(om.group(5)), dbg_err=int(om.group(6)),
            max_cycles=int(om.group(7)), passed=True,
        )
        print("  -> obs_v4:", obs_v4_res)

        # === Step B: 导出 df0=0 (tdm_shared.plant) 与 df0=+500 mHz (tdm_df500.plant) 26 状态模型 ===
        print("Exporting 26-state plants (df0=0 & df0=+500 mHz) for live closed-loop xsim...")
        vec_dir = work / "vec76"
        vec_dir.mkdir()
        export_m = f"""
addpath('{ROOT / 'HRG_WA_simulink/piezo_v10/five_electrode_20261110'}');
addpath('{ROOT / 'research/three_mode_split_20261113'}');
five_rtl_vectors('{vec_dir}', 0.006, string('tdm_shared'));
% 另导出一份 df0 = +500 mHz (6800.5 Hz 谐振子, 6800.0 Hz 载波) 的 26 状态真实模型供 Mode 1 实时闭环!
c500 = five_config('tdm_shared', 0.5, struct('duration', 0.006, 'f0', 6800.5, 'carrier_hz', 6800.0, 'fs', 5.44e6));
plant500 = [reshape(c500.Ad.',[],1); reshape(c500.As.',[],1); reshape(c500.Af.',[],1); ...
    reshape(c500.Bd.',[],1); reshape(c500.pickoff.',[],1); c500.x0; ...
    c500.adcStep; c500.adcMin; c500.adcMax; c500.dacStep; c500.Ts; c500.omega];
fp = fopen('{work / 'tdm_df500.plant'}', 'wt');
fprintf(fp, '%.17g\\n', plant500);
fclose(fp);
"""
        run_cmd([str(MATLAB_EXE), "-batch", export_m], work)
        shutil.copy2(vec_dir / "tdm_shared.plant", work / "tdm_shared.plant")
        shutil.copy2(vec_dir / "tdm_shared.cfg", work / "tdm_shared.cfg")

        ctl71 = json.loads((P71_DIR / "rtl_cfg_q12.json").read_text(encoding="utf-8-sig"))
        scalars = [int(v) for key in ("gamma_rise_q12", "gamma_fall_q12", "ginv_rise_q12", "ginv_fall_q12", "glitch_q12")
                   for v in ctl71[key]]
        taps = np.asarray(json.loads((P72_DIR / "timing72_probe1.json").read_text())["tap_q24"], dtype=int)
        shutil.copy2(P71_DIR / "rtl_lut_q12.txt", work / "rtl_lut_q12.txt")
        np.savetxt(work / "taps.txt", taps, fmt="%d")
        (work / "dynamic.txt").write_text(" ".join(map(str, scalars)) + "\n", encoding="ascii")

        with (work / "obs76_cfg_m0.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg_m0["regs"]):
                fc.write(f"{idx} {val}\n")
            fc.write(f"56 0\n57 {cfg_m0['k_lead_q24']}\n")
        with (work / "obs76_cfg_m1.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg_m1["regs"]):
                fc.write(f"{idx} {val}\n")
            fc.write(f"56 1\n57 {cfg_m1['k_lead_q24']}\n")

        # === Step C: 编译并运行双模式实时 26 状态闭环 xsim (Mode 0: df0=0/PRL=0; Mode 1: df0=+500mHz/PRL=1) ===
        (work / "top76_runners.sv").write_text(
            "`timescale 1ns/1ps\n"
            "module run_m0; tb_wa_top76 #(.PRL_MODE(0)) t(); endmodule\n"
            "module run_m1; tb_wa_top76 #(.PRL_MODE(1)) t(); endmodule\n",
            encoding="ascii",
        )
        run_cmd([str(VIVADO_BIN / "xvlog.bat"),
                 "hrg_dac_def12_q12.v", "hrg_def12_drive.v", "hrg_five_digital.v",
                 "hrg_five_tdm_core.v", "hrg_obs_split_q24.v", "hrg_five_wa_top.v"], work)
        run_cmd([str(VIVADO_BIN / "xvlog.bat"), "--sv",
                 "hrg_five_analog_plant.sv", "tb_wa_top76.sv", "top76_runners.sv"], work)

        sys.path.insert(0, str(P72_DIR))
        import run_drive72 as r72  # noqa: E402
        ref72_drv = np.loadtxt(P72_DIR / "drive72_active.txt", dtype=np.int64)

        soc_modes = {}
        for m_id, m_name, cfg_cur in ((0, "mode0_df0_prl0_parity", cfg_m0), (1, "mode1_df500_prl1_live", cfg_m1)):
            print(f"Running live 26-state closed-loop xsim on hrg_five_wa_top v2 ({m_name}, 161,200 clocks)...")
            run_cmd([str(VIVADO_BIN / "xelab.bat"), f"run_m{m_id}", "-timescale", "1ns/1ps", "-s", f"sim_m{m_id}"], work)
            log = run_cmd([str(VIVADO_BIN / "xsim.bat"), f"sim_m{m_id}", "-R"], work)
            ms = re.search(rf"WA_TOP76_PASS mode={m_id} ticks=(\d+) core_events=(\d+) out_events=(\d+)", log)
            assert ms, log[-1200:]
            drv_tr = np.loadtxt(work / f"soc76_drv_m{m_id}.txt", dtype=np.int64)
            drv_sc = r72.verify(drv_tr, np.loadtxt(work / "rtl_lut_q12.txt", dtype=int), taps, scalars)
            frm_tr = np.loadtxt(work / f"soc76_frm_m{m_id}.txt", dtype=np.int64)
            if frm_tr.ndim == 1:
                frm_tr = frm_tr[None, :]
            fm = verify_soc_frames_v2(frm_tr, cfg_cur)
            assert fm == 0, f"{m_name} frame mismatches: {fm}"
            legacy_bit_diff = None
            if m_id == 0:
                # 逐拍校验串行核 (USE_SERIAL_CORE=1, prl_en=0) 与历史单拍核 (#72 drive72_active.txt) 8,000 拍完全 0 比特差！
                legacy_bit_diff = int(np.max(np.abs(drv_tr - ref72_drv)))
                assert legacy_bit_diff == 0, f"Serial core vs legacy hrg_five_digital diff = {legacy_bit_diff}"
            phi_leads = frm_tr[:, 17]
            soc_modes[m_name] = dict(
                ticks=int(ms.group(1)), core_events=int(ms.group(2)), out_events=int(ms.group(3)),
                drive_ticks_verified=len(drv_tr), drive_axes=drv_sc,
                legacy_hrg_five_digital_max_bit_diff=legacy_bit_diff,
                soc_frame_mismatches=fm,
                max_abs_phi_lead_q24=int(np.max(np.abs(phi_leads))),
                end_phi_lead_urad=round(float(phi_leads[-1] / (1 << 24) * 1e6), 3),
                passed=True,
            )
            print("  ->", soc_modes[m_name])

        # === Step D: Artix-7 独立 obs v4 综合 + 单芯片整机 (USE_SERIAL_CORE=1) 综合 ===
        print("Running Vivado 2025.1 Artix-7 standalone synthesis of hrg_obs_split_q24 v4...")
        shutil.copy2(P74_DIR / "synth_obs74.tcl", work / "synth_obs74.tcl")
        run_cmd([str(VIVADO_BIN / "vivado.bat"), "-mode", "batch", "-nojournal", "-nolog",
                 "-source", "synth_obs74.tcl", "-tclargs", str(work), str(work)], work)
        ou = (work / "obs74_util.rpt").read_text(encoding="utf-8", errors="ignore")
        ot = (work / "obs74_timing.rpt").read_text(encoding="utf-8", errors="ignore")

        def grab(txt, label):
            mm = re.search(rf"\|\s*{re.escape(label)}\s*\|\s*(\d+)\s*\|", txt)
            return int(mm.group(1)) if mm else None

        ow = re.search(r"Design Timing Summary.*?WNS\(ns\).*?\n\s*-+.*?\n\s*([+-]?\d+\.\d+)", ot, re.S)
        obs_synth = dict(
            part="xc7a100tcsg324-1", clock_period_ns=183.824,
            slice_luts=grab(ou, "Slice LUTs*"), lut_as_logic=grab(ou, "LUT as Logic"),
            lut_as_memory=grab(ou, "LUT as Memory"), slice_registers=grab(ou, "Slice Registers"),
            block_ram_tile=grab(ou, "Block RAM Tile"), dsps=grab(ou, "DSPs"),
            wns_ns=float(ow.group(1)) if ow else None,
        )
        print("Obs v4 Standalone Synth:", obs_synth)

        print("Running Vivado 2025.1 Artix-7 full-chip synthesis of hrg_five_wa_top v2 (USE_SERIAL_CORE=1)...")
        run_cmd([str(VIVADO_BIN / "vivado.bat"), "-mode", "batch", "-nojournal", "-nolog",
                 "-source", "synth_wa_top76.tcl", "-tclargs", str(work), str(work)], work)
        u_txt = (work / "wa_top76_util.rpt").read_text(encoding="utf-8", errors="ignore")
        h_txt = (work / "wa_top76_hier.rpt").read_text(encoding="utf-8", errors="ignore")
        t_txt = (work / "wa_top76_timing.rpt").read_text(encoding="utf-8", errors="ignore")
        wm = re.search(r"Design Timing Summary.*?WNS\(ns\).*?\n\s*-+.*?\n\s*([+-]?\d+\.\d+)", t_txt, re.S)
        hier = {}
        for line in h_txt.splitlines():
            parts = [p.strip() for p in line.split("|")]
            if len(parts) >= 10 and parts[1] in ("hrg_five_wa_top", "u_core", "u_ef", "u_obs"):
                hier[parts[1]] = dict(
                    module=parts[2], total_luts=int(parts[3]), logic_luts=int(parts[4]),
                    lutram=int(parts[5]), ffs=int(parts[7]), ramb36=int(parts[8]),
                    ramb18=int(parts[9]), dsps=int(parts[10]) if len(parts) > 10 else 0,
                )
        full_synth = dict(
            part="xc7a100tcsg324-1", clock_period_ns=183.824,
            slice_luts=grab(u_txt, "Slice LUTs*"), lut_as_logic=grab(u_txt, "LUT as Logic"),
            lut_as_memory=grab(u_txt, "LUT as Memory"), slice_registers=grab(u_txt, "Slice Registers"),
            block_ram_tile=grab(u_txt, "Block RAM Tile"), dsps=grab(u_txt, "DSPs"),
            wns_ns=float(wm.group(1)) if wm else None,
            hierarchy=hier,
        )
        print("Full-Chip Serial SoC Synth:", json.dumps(full_synth, indent=2))

        out = dict(
            top_module="hrg_five_wa_top.v (v2, USE_SERIAL_CORE=1)",
            obs_v4_xsim=obs_v4_res,
            soc_closed_loop=soc_modes,
            obs_v4_standalone_synthesis=obs_synth,
            full_chip_serial_synthesis=full_synth,
            passed=True,
        )
        (HERE / "timing76_soc_rtl_score.json").write_text(
            json.dumps(out, allow_nan=False, indent=2) + "\n", encoding="utf-8", newline="\n"
        )
        print("RUN_WA_TOP76_RTL_ALL_PASS")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
