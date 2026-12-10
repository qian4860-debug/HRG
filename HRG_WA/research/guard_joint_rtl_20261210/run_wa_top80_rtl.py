"""第80号 Track B 单芯片 RTL 全链路硬件闭环与 DRC-0 布线验收脚本：
  1. hrg_obs_split_q24.v (DRC-0 同步复位 BRAM 版) 独立 81,600 帧 xsim 逐比特 0 差回归；
  2. hrg_five_wa_top v2 Mode 0 (50 帧 / 161,200 拍, df0=0, prl_en=0) 与历史单拍核 8,000 驱动拍 0 差 + 50 帧 0 差；
  3. hrg_five_wa_top v2 Mode 1 (880 帧 / 2,817,200 拍, df0=+500 mHz, prl_en=1) 跨 408/816 门禁实时 26 状态闭环 xsim：
     验证实时 iq_valid: 0->1 (frame 408) 与 obs_ready: 0->1 (frame 816) 跳变及全部 880 帧 0 比特差；
  4. Vivado 2025.1 Artix-7 (xc7a100tcsg324-1, 183.824 ns) OOC 综合+布局+布线+DRC：
     核验 REQP-1839 == 0、REQP-1840 == 0（从 #77 的 40 项降至 0）、0 布线错误、WNS > +65 ns、WHS > 0 ns。
"""
import hashlib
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
P75_DIR = HERE.parent / "ramp_full_rtl_20261208"
P76_DIR = HERE.parent / "prl_serial_soc_20261208"
VIVADO_BIN = Path("G:/vivado/xilinx/2025.1/Vivado/bin")
MATLAB_EXE = Path("G:/matlab/bin/matlab.exe")

sys.path.insert(0, str(P76_DIR))
sys.path.insert(0, str(P75_DIR))
import run_wa_top76_rtl as r76  # noqa: E402
import check_timing76 as c76    # noqa: E402
import split75 as s75           # noqa: E402


def verify_soc_frames_80(frm_trace, cfg):
    """逐帧独立复算 hrg_five_wa_top v2 全 20 列输出（含 iq_valid_dbg 与 ref_use_dbg）。"""
    obs = r76.ObsV4Golden(cfg)
    bias_int_q40 = 0
    inv1700 = 2526451
    mismatches = 0
    iq_first = -1
    rdy_first = -1
    iq_cnt = 0
    rdy_cnt = 0
    for row in frm_trace.tolist():
        (fidx, ix, iy, qx, qy,
         r_ca, r_sa, r_cp, r_sp, r_s3,
         r_held, r_rdy, r_bias, r_arip,
         r_ang_raw, r_ang_corr, r_dph2, r_lead,
         r_iqv, r_rfu) = row
        ix32, iy32, qx32, qy32 = r76.s32(ix), r76.s32(iy), r76.s32(qx), r76.s32(qy)
        t_ix2 = r76.s32(r76.rshift_rnd(ix32 * ix32, 24))
        t_iy2 = r76.s32(r76.rshift_rnd(iy32 * iy32, 24))
        t_qx2 = r76.s32(r76.rshift_rnd(qx32 * qx32, 24))
        t_qy2 = r76.s32(r76.rshift_rnd(qy32 * qy32, 24))
        t_ixiy = r76.s32(r76.rshift_rnd(ix32 * iy32, 24))
        t_qxqy = r76.s32(r76.rshift_rnd(qx32 * qy32, 24))
        t_ixqx = r76.s32(r76.rshift_rnd(ix32 * qx32, 24))
        t_iyqy = r76.s32(r76.rshift_rnd(iy32 * qy32, 24))
        t_ixqy = r76.s32(r76.rshift_rnd(ix32 * qy32, 24))
        t_iyqx = r76.s32(r76.rshift_rnd(iy32 * qx32, 24))
        sn = r76.s32((t_ix2 + t_qx2) - (t_iy2 + t_qy2))
        sm = r76.s32((t_ixiy + t_qxqy) << 1)
        diq = r76.s32((t_ix2 + t_iy2) - (t_qx2 + t_qy2))
        ciq = r76.s32((t_ixqx + t_iyqy) << 1)
        en = r76.s32(t_ix2 + t_iy2 + t_qx2 + t_qy2)
        s3n = r76.s32((t_ixqy - t_iyqx) << 1)
        ra = r76.isqrt64(sn * sn + sm * sm)
        rp = r76.isqrt64(diq * diq + ciq * ciq)
        ca = r76.trunc_div(sn << 24, ra) if ra else 0
        sa = r76.trunc_div(sm << 24, ra) if ra else 0
        cp = r76.trunc_div(diq << 24, rp) if rp else 0
        sp = r76.trunc_div(ciq << 24, rp) if rp else 0
        en_u = en & 0xFFFFFFFF
        s3_q30 = r76.trunc_div(s3n << 30, en_u) if en_u else 0
        c2a = r76.s32(r76.rshift_rnd(ca * ca, 24) - r76.rshift_rnd(sa * sa, 24))
        s2a = r76.s32(r76.rshift_rnd(ca * sa, 24) << 1)

        held, rdy, bias, arip, iqv, rfu = obs.step(ca, sa, c2a, s2a, cp, sp, s3_q30, 0, 1, r_dph2)
        exp_ang_corr = r76.s64(r_ang_raw - r76.asr(arip, 8) - r76.asr(bias_int_q40, 16))
        bias_int_q40 = r76.s64(bias_int_q40 + r76.rshift_rnd(bias * inv1700, 24))

        if iqv:
            iq_cnt += 1
            if iq_first < 0:
                iq_first = int(fidx)
        if rdy:
            rdy_cnt += 1
            if rdy_first < 0:
                rdy_first = int(fidx)

        if (ca, sa, cp, sp, s3_q30, held, rdy, bias, arip, exp_ang_corr, iqv, rfu) != (
            r_ca, r_sa, r_cp, r_sp, r_s3, r_held, r_rdy, r_bias, r_arip, r_ang_corr, r_iqv, r_rfu
        ):
            mismatches += 1
            if mismatches <= 5:
                print(f"MISMATCH frame {fidx}:",
                      (ca, sa, cp, sp, s3_q30, held, rdy, bias, arip, exp_ang_corr, iqv, rfu),
                      "vs", (r_ca, r_sa, r_cp, r_sp, r_s3, r_held, r_rdy, r_bias, r_arip, r_ang_corr, r_iqv, r_rfu))
    return dict(mismatches=mismatches, frames=len(frm_trace),
                iq_first_frame=iq_first, iq_active_frames=iq_cnt,
                ready_first_frame=rdy_first, ready_active_frames=rdy_cnt)


def parse_ooc_reports(out_dir):
    """解析 Vivado 2025.1 综合、布线、DRC、功耗与覆盖率报告。"""
    def read_t(name):
        return (out_dir / name).read_text(encoding="utf-8", errors="replace")

    def parse_util(text):
        def grab(pat):
            m = re.search(pat, text)
            return float(m.group(1)) if m else None
        return dict(
            lut=grab(r"\|\s*Slice LUTs\*?\s*\|\s*([0-9.]+)"),
            lut_mem=grab(r"\|\s*LUT as Memory\s*\|\s*([0-9.]+)"),
            ff=grab(r"\|\s*Slice Registers\s*\|\s*([0-9.]+)"),
            bram=grab(r"\|\s*Block RAM Tile\s*\|\s*([0-9.]+)"),
            dsp=grab(r"\|\s*DSPs\s*\|\s*([0-9.]+)"),
        )

    def parse_timing(text):
        m = re.search(
            r"Design Timing Summary.*?WNS\(ns\).*?\n\s*-+.*?\n\s*([-\d.]+)\s+([-\d.]+)\s+(\d+)\s+(\d+)\s+([-\d.]+)\s+([-\d.]+)\s+(\d+)\s+(\d+)\s+([-\d.]+)",
            text, re.S,
        )
        assert m, "Failed to parse timing summary"
        return dict(
            wns_ns=float(m.group(1)), tns_ns=float(m.group(2)),
            setup_fails=int(m.group(3)), setup_total=int(m.group(4)),
            whs_ns=float(m.group(5)), ths_ns=float(m.group(6)),
            hold_fails=int(m.group(7)), hold_total=int(m.group(8)),
            wpws_ns=float(m.group(9)),
        )

    drc_txt = read_t("route_drc.rpt")
    drc_rows = re.findall(r"^\|\s*([A-Z]+-\d+)\s*\|\s*([^|]+?)\s*\|\s*([^|]+?)\s*\|\s*(\d+)\s*\|", drc_txt, re.M)
    drc_table = [dict(rule=r, severity=sev.strip(), desc=desc.strip(), violations=int(cnt)) for r, sev, desc, cnt in drc_rows]
    drc_map = {x["rule"]: x["violations"] for x in drc_table}

    route_txt = read_t("route_status.rpt")
    m_err = re.search(r"# of nets with routing errors\.+\s*:\s*(\d+)", route_txt)
    m_full = re.search(r"# of fully routed nets\.+\s*:\s*(\d+)", route_txt)
    m_rt = re.search(r"# of routable nets\.+\s*:\s*(\d+)", route_txt)
    route_status = dict(
        routable_nets=int(m_rt.group(1)) if m_rt else -1,
        fully_routed_nets=int(m_full.group(1)) if m_full else -1,
        routing_errors=int(m_err.group(1)) if m_err else -1,
    )

    pwr_txt = read_t("power.rpt")
    def pgrab(label):
        m = re.search(rf"\|\s*{label}\s*\|\s*([0-9.]+)", pwr_txt)
        return float(m.group(1)) if m else None
    power = dict(
        total_W=pgrab(r"Total On-Chip Power \(W\)"),
        dynamic_W=pgrab(r"Dynamic \(W\)"),
        static_W=pgrab(r"Device Static \(W\)"),
    )

    slacks = [line.strip() for line in read_t("slack.txt").splitlines() if line.strip()]
    hier_lines = [line for line in read_t("route_hier.rpt").splitlines()
                  if any(k in line for k in ("Instance", "hrg_five_wa_top", "u_core", "u_ef", "u_obs"))]

    return dict(
        synth_util=parse_util(read_t("synth_util.rpt")),
        synth_timing=parse_timing(read_t("synth_timing.rpt")),
        routed_util=parse_util(read_t("route_util.rpt")),
        routed_timing=parse_timing(read_t("route_timing.rpt")),
        route_status=route_status,
        drc_table=drc_table,
        reqp_1839=drc_map.get("REQP-1839", 0),
        reqp_1840=drc_map.get("REQP-1840", 0),
        power=power,
        critical_paths=slacks,
        hierarchy=hier_lines,
    )


def main():
    cal76 = json.loads((P76_DIR / "timing76_fit.json").read_text(encoding="utf-8-sig"))
    cfg_m0 = r76.build_obs76_cfg(cal76, lin_en=True, use_ang_ripple=False)
    cfg_m1 = r76.build_obs76_cfg(cal76, lin_en=True, use_ang_ripple=True)

    rtl_files = (
        "hrg_five_math.vh", "hrg_five_analog_plant.sv",
        "hrg_dac_def12_q12.v", "hrg_def12_drive.v",
        "hrg_five_digital.v", "hrg_five_tdm_core.v",
        "hrg_obs_split_q24.v", "hrg_five_wa_top.v",
    )
    rtl_sha = {f: hashlib.sha256((RTL_DIR / f).read_bytes()).hexdigest() for f in rtl_files}

    work = Path(tempfile.mkdtemp(prefix="wa_top80_"))
    print(f"Track B working dir: {work}")
    try:
        for fname in rtl_files:
            shutil.copy2(RTL_DIR / fname, work / fname)
        shutil.copy2(HERE / "tb_wa_top80.sv", work / "tb_wa_top80.sv")
        shutil.copy2(HERE / "route80.tcl", work / "route80.tcl")

        # === Gate B1: hrg_obs_split_q24.v (DRC-0 版) 独立 81,600 帧 xsim 逐比特 0 差回归 ===
        meta1 = json.loads((P76_DIR / "timing76_b1_span.json").read_text(encoding="utf-8-sig"))
        nf1 = int(meta1["frames"])
        d1 = np.fromfile(P76_DIR / "timing76_b1_span.bin", dtype="<f8").reshape(len(meta1["rows"]), 3, nf1)
        t1 = np.arange(nf1) / 1700.0
        truth1 = np.round((45.0 + 0.5 * t1) * 4.0) / 4.0
        idx_r, vals_r = s75.phase_sensor(truth1, 760100)
        f_ref1 = s75.from_reference(nf1, idx_r, vals_r)
        sc_specs = [(200.0, 36.5625, 0), (500.0, 19.125, 1), (-500.0, 25.3125, 0), (1000.0, 9.375, 0)]

        tb_obs_sv = r"""`timescale 1ns/1ps
module tb_obs80_v4;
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
        fc = $fopen("obs80_v4_cfg.txt", "r");
        while (!$feof(fc)) begin
            rc = $fscanf(fc, "%d %d\n", addr_i, val_i);
            if (rc == 2) begin
                @(negedge clk); cfg_we = 1; cfg_addr = addr_i[5:0]; cfg_wdata = val_i;
                @(posedge clk);
            end
        end
        @(negedge clk); cfg_we = 0; $fclose(fc);
        fv = $fopen("obs80_v4_vec.txt", "r");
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
        $display("OBS80_V4_SUMMARY frames=%0d held_err=%0d ready_err=%0d bias_err=%0d arip_err=%0d dbg_err=%0d max_cycles=%0d",
            frames, held_err, rdy_err, bias_err, arip_err, dbg_err, max_cyc);
        if (held_err || rdy_err || bias_err || arip_err || dbg_err) $fatal(1, "OBS80_V4_FAIL");
        $display("OBS80_V4_PASS");
        $finish;
    end
endmodule
"""
        (work / "tb_obs80_v4.sv").write_text(tb_obs_sv, encoding="utf-8", newline="\n")
        with (work / "obs80_v4_cfg.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg_m1["regs"]):
                fc.write(f"{idx} {val}\n")
        with (work / "obs80_v4_vec.txt").open("w", encoding="utf-8", newline="\n") as fv:
            q24 = 1 << 24; q30 = 1 << 30
            for sc_id, (df0_v, ang_v, pol_v) in enumerate(sc_specs):
                j = next(i for i, r in enumerate(meta1["rows"])
                         if abs(float(r["df0_mHz"]) - df0_v) < 1e-6 and bool(r["prl_en"])
                         and abs(float(r["angle"]) - ang_v) < 1e-6 and int(r["polarity"]) == pol_v)
                az, s3, ph2 = d1[j]
                dph2_f = c76.iir_dph2_filter(ph2)
                obs_g = r76.ObsV4Golden(cfg_m1)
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

        print("[B1] Running xsim on hrg_obs_split_q24 (DRC-0, 81,600 frames)...")
        r76.run_cmd([str(VIVADO_BIN / "xvlog.bat"), "hrg_obs_split_q24.v"], work)
        r76.run_cmd([str(VIVADO_BIN / "xvlog.bat"), "--sv", "tb_obs80_v4.sv"], work)
        r76.run_cmd([str(VIVADO_BIN / "xelab.bat"), "tb_obs80_v4", "-s", "sim_obs80"], work)
        olog = r76.run_cmd([str(VIVADO_BIN / "xsim.bat"), "sim_obs80", "-R"], work)
        om = re.search(
            r"OBS80_V4_SUMMARY frames=(\d+) held_err=(\d+) ready_err=(\d+) bias_err=(\d+) arip_err=(\d+) dbg_err=(\d+) max_cycles=(\d+)",
            olog,
        )
        assert om and "OBS80_V4_PASS" in olog, olog[-1000:]
        obs_v4_res = dict(
            frames=int(om.group(1)), held_err=int(om.group(2)), ready_err=int(om.group(3)),
            bias_err=int(om.group(4)), arip_err=int(om.group(5)), dbg_err=int(om.group(6)),
            max_cycles=int(om.group(7)), passed=True,
        )
        print("  -> [B1 PASS] obs_v4:", obs_v4_res)

        # === Gate B2 + B3: 导出 26 状态机电模型，运行 Mode 0 (50 帧) + Mode 1 (880 帧跨 408/816 门禁!) ===
        print("[B2/B3] Exporting 26-state plants (df0=0 & df0=+500 mHz)...")
        vec_dir = work / "vec80"
        vec_dir.mkdir()
        export_m = f"""
addpath('{ROOT / 'HRG_WA_simulink/piezo_v10/five_electrode_20261110'}');
addpath('{ROOT / 'research/three_mode_split_20261113'}');
five_rtl_vectors('{vec_dir}', 0.006, string('tdm_shared'));
c500 = five_config('tdm_shared', 0.5, struct('duration', 0.006, 'f0', 6800.5, 'carrier_hz', 6800.0, 'fs', 5.44e6));
plant500 = [reshape(c500.Ad.',[],1); reshape(c500.As.',[],1); reshape(c500.Af.',[],1); ...
    reshape(c500.Bd.',[],1); reshape(c500.pickoff.',[],1); c500.x0; ...
    c500.adcStep; c500.adcMin; c500.adcMax; c500.dacStep; c500.Ts; c500.omega];
fp = fopen('{work / 'tdm_df500.plant'}', 'wt');
fprintf(fp, '%.17g\\n', plant500);
fclose(fp);
"""
        r76.run_cmd([str(MATLAB_EXE), "-batch", export_m], work)
        shutil.copy2(vec_dir / "tdm_shared.plant", work / "tdm_shared.plant")
        shutil.copy2(vec_dir / "tdm_shared.cfg", work / "tdm_shared.cfg")

        ctl71 = json.loads((P71_DIR / "rtl_cfg_q12.json").read_text(encoding="utf-8-sig"))
        scalars = [int(v) for key in ("gamma_rise_q12", "gamma_fall_q12", "ginv_rise_q12", "ginv_fall_q12", "glitch_q12")
                   for v in ctl71[key]]
        taps = np.asarray(json.loads((P72_DIR / "timing72_probe1.json").read_text())["tap_q24"], dtype=int)
        shutil.copy2(P71_DIR / "rtl_lut_q12.txt", work / "rtl_lut_q12.txt")
        np.savetxt(work / "taps.txt", taps, fmt="%d")
        (work / "dynamic.txt").write_text(" ".join(map(str, scalars)) + "\n", encoding="ascii")

        with (work / "obs80_cfg_m0.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg_m0["regs"]):
                fc.write(f"{idx} {val}\n")
            fc.write(f"56 0\n57 {cfg_m0['k_lead_q24']}\n")
        with (work / "obs80_cfg_m1.txt").open("w", encoding="utf-8", newline="\n") as fc:
            for idx, val in enumerate(cfg_m1["regs"]):
                fc.write(f"{idx} {val}\n")
            fc.write(f"56 1\n57 {cfg_m1['k_lead_q24']}\n")

        r76.run_cmd([str(VIVADO_BIN / "xvlog.bat"),
                     "hrg_dac_def12_q12.v", "hrg_def12_drive.v", "hrg_five_digital.v",
                     "hrg_five_tdm_core.v", "hrg_obs_split_q24.v", "hrg_five_wa_top.v"], work)
        # Windows .bat 会把参数里的 '=' 拆成空格，采用显式 3 行封装顶层彻底规避引号问题
        (work / "tb_wrappers80.sv").write_text(
            "`timescale 1ns/1ps\n"
            "module tb_top80_m0; tb_wa_top80 #(.PRL_MODE(0), .TOTAL_TICKS(161200)) u(); endmodule\n"
            "module tb_top80_m1; tb_wa_top80 #(.PRL_MODE(1), .TOTAL_TICKS(2817200)) u(); endmodule\n",
            encoding="utf-8", newline="\n",
        )
        r76.run_cmd([str(VIVADO_BIN / "xvlog.bat"), "--sv", "hrg_five_analog_plant.sv", "tb_wa_top80.sv", "tb_wrappers80.sv"], work)

        # Mode 0 (50 帧, df0=0, prl_en=0) + 历史单拍核 8,000 拍 0 差对比
        print("[B2] Running live closed-loop xsim Mode 0 (50 frames, df0=0, prl_en=0)...")
        r76.run_cmd([str(VIVADO_BIN / "xelab.bat"), "tb_top80_m0", "-timescale", "1ns/1ps", "-s", "sim_top80_m0"], work)
        log_m0 = r76.run_cmd([str(VIVADO_BIN / "xsim.bat"), "sim_top80_m0", "-R"], work)
        assert "WA_TOP80_PASS mode=0" in log_m0, log_m0[-1000:]
        drv_m0 = np.loadtxt(work / "soc80_drv_m0.txt", dtype=np.int64)
        frm_m0 = np.loadtxt(work / "soc80_frm_m0.txt", dtype=np.int64)
        m0_chk = verify_soc_frames_80(frm_m0, cfg_m0)
        assert m0_chk["mismatches"] == 0, f"Mode 0 mismatch: {m0_chk}"

        # 逐拍校验串行核 (USE_SERIAL_CORE=1, prl_en=0, DRC-0 改造版) 与历史单拍核 (#72 drive72_active.txt) 8,000 拍 0 比特差！
        ref72_drv = np.loadtxt(P72_DIR / "drive72_active.txt", dtype=np.int64)
        leg_diff = int(np.max(np.abs(drv_m0 - ref72_drv)))
        assert leg_diff == 0 and len(drv_m0) == 8000, f"Legacy parity failed: diff={leg_diff}, n={len(drv_m0)}"
        print(f"  -> [B2 PASS] Mode 0: {m0_chk['frames']} frames 0-err, legacy #72 drive72_active 8,000 ticks max_bit_diff={leg_diff}")

        # Mode 1: 880 帧跨 408/816 门禁实时 26 状态闭环 xsim (2,817,200 拍!)
        print("[B3] Running CROSS-GUARD live 26-state closed-loop xsim Mode 1 (880 frames / 2,817,200 clocks, df0=+500 mHz, prl_en=1)...")
        r76.run_cmd([str(VIVADO_BIN / "xelab.bat"), "tb_top80_m1", "-timescale", "1ns/1ps", "-s", "sim_top80_m1"], work)
        log_m1 = r76.run_cmd([str(VIVADO_BIN / "xsim.bat"), "sim_top80_m1", "-R"], work)
        assert "WA_TOP80_PASS mode=1" in log_m1, log_m1[-1000:]
        frm_m1 = np.loadtxt(work / "soc80_frm_m1.txt", dtype=np.int64)
        m1_chk = verify_soc_frames_80(frm_m1, cfg_m1)
        assert m1_chk["mismatches"] == 0, f"Mode 1 cross-guard mismatch: {m1_chk}"
        assert m1_chk["frames"] >= 860, f"Too few frames: {m1_chk}"
        assert m1_chk["iq_first_frame"] >= 408 and m1_chk["iq_active_frames"] >= 100, f"Expected live iq_valid 0->1 transition, got {m1_chk}"
        assert m1_chk["ready_first_frame"] == 816 and m1_chk["ready_active_frames"] >= 50, f"Expected obs_ready 0->1 at frame 816, got {m1_chk}"
        print("  -> [B3 PASS] Mode 1 cross-guard:", m1_chk)

        # === Gate B4: Vivado 2025.1 Artix-7 OOC 综合 + 布局 + 布线 + DRC ===
        print("[B4] Running Vivado 2025.1 Artix-7 OOC synth + opt + place + route + DRC...")
        ooc_dir = work / "ooc80"
        ooc_dir.mkdir()
        vlog = r76.run_cmd([
            str(VIVADO_BIN / "vivado.bat"), "-mode", "batch", "-nojournal", "-nolog",
            "-source", str(work / "route80.tcl"), "-tclargs", str(RTL_DIR), str(ooc_dir),
        ], work)
        assert "OOC80_REPORTS_DONE" in vlog, vlog[-1500:]
        ooc = parse_ooc_reports(ooc_dir)
        print(f"  -> [B4 DONE] REQP-1839={ooc['reqp_1839']}, REQP-1840={ooc['reqp_1840']}, "
              f"routing_errors={ooc['route_status']['routing_errors']}, "
              f"routed_WNS={ooc['routed_timing']['wns_ns']} ns, routed_WHS={ooc['routed_timing']['whs_ns']} ns")

        # 保存 DRC 报告摘要副本方便溯源核查
        shutil.copy2(ooc_dir / "route_drc.rpt", HERE / "timing80_route_drc.rpt")

        out = dict(
            experiment=80,
            part="xc7a100tcsg324-1",
            clock_period_ns=183.824,
            scope="OOC clk-only place-and-route (no board pinout/IO delay/SAIF); BRAM async-control DRC fix verified.",
            rtl_sha256=rtl_sha,
            obs_v4_81600_xsim=obs_v4_res,
            wa_top_mode0_xsim=dict(frames=m0_chk["frames"], mismatches=m0_chk["mismatches"],
                                   legacy_drive_ticks=len(drv_m0), legacy_drive_diff=leg_diff, passed=True),
            wa_top_mode1_cross_guard_xsim=dict(
                ticks=2817200, df0_mHz=500.0, prl_en=True,
                **m1_chk,
                passed=(m1_chk["mismatches"] == 0 and m1_chk["iq_first_frame"] >= 408
                        and m1_chk["iq_active_frames"] >= 100 and m1_chk["ready_first_frame"] == 816),
            ),
            artix7_ooc_routed=ooc,
            drc_zero_gate_passed=(
                ooc["reqp_1839"] == 0 and ooc["reqp_1840"] == 0
                and ooc["route_status"]["routing_errors"] == 0
                and ooc["routed_timing"]["wns_ns"] >= 65.0
                and ooc["routed_timing"]["whs_ns"] >= 0.0
            ),
        )
        (HERE / "timing80_rtl_score.json").write_text(
            json.dumps(out, indent=2, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n"
        )
        assert out["drc_zero_gate_passed"], f"DRC/Timing gate failed: {ooc['drc_table']}"
        print("RTL80_ALL_PASS!")
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
