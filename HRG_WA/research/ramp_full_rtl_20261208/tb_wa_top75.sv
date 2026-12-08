`timescale 1ns/1ps
// 第75号整机单芯片统一数字后端 (hrg_five_wa_top) 26状态实时机电闭环回归台架。
// 实时闭合：hrg_five_analog_plant(26状态) <-> ADC16 <-> hrg_five_digital(USE_DEF12=1)
//           <-> 零CORDIC代数Stokes提取器 <-> hrg_obs_split_q24(lin_trend_en=1) <-> 因果Q40/Q24角积分。
// 运行 160,000 时钟（50 个完整分时帧 = 40,000 驱动拍 + 120,000 关断拍），逐帧记录供 Python 零差核对。
module tb_wa_top75;
    reg clk = 1'b0, reset_n = 1'b0, adc_overrange = 1'b0;
    reg signed [15:0] adc_x = 16'sd0, adc_y = 16'sd0;
    reg [190:0] def12_cfg = 191'd0;
    reg [1023:0] det = 1024'd0, drv = 1024'd0;
    reg signed [63:0] coeff [0:37];

    reg               obs_cfg_we = 1'b0;
    reg        [5:0]  obs_cfg_addr = 6'd0;
    reg signed [31:0] obs_cfg_wdata = 32'sd0;
    reg signed [23:0] ref_df_q16 = 24'sd0;
    reg               ref_valid = 1'b1;

    wire drive, sense, valid, core_pub, angle_ok, lost, clip;
    wire signed [11:0] dx, dy;
    wire signed [63:0] ang_raw, ang_corr;
    wire out_pub, obs_ready;
    wire signed [23:0] held_df;
    wire signed [31:0] bias_q32;
    wire signed [25:0] d_ca, d_sa, d_cp, d_sp;
    wire signed [31:0] d_s3;

    hrg_five_wa_top #(
        .TDM(1), .ADC_BITS(16), .DAC_BITS(12),
        .ADC_LATENCY(5), .DAC_DIVISOR(1), .USE_DEF12(1)
    ) dut (
        .clk(clk), .reset_n(reset_n),
        .adc_x(adc_x), .adc_y(adc_y), .adc_overrange(adc_overrange),
        .detect_matrix(det), .drive_matrix(drv),
        .minimum_energy(coeff[32]), .minimum_linearity(coeff[33]),
        .intrinsic_damping(coeff[34]), .agc_gain(coeff[35]),
        .quadrature_gain(coeff[36]), .angle_scale(coeff[37]),
        .seed_ticks(32'd0), .seed_command(256'd0),
        .def12_config(def12_cfg),
        .obs_cfg_we(obs_cfg_we), .obs_cfg_addr(obs_cfg_addr), .obs_cfg_wdata(obs_cfg_wdata),
        .ref_df_q16(ref_df_q16), .ref_valid(ref_valid),
        .drive_on(drive), .sense_on(sense), .sample_valid(valid),
        .dac_x(dx), .dac_y(dy), .dac_clip(clip),
        .core_published(core_pub), .angle_valid(angle_ok), .tracking_lost(lost),
        .angle_raw_q24(ang_raw),
        .out_published(out_pub), .angle_corr_q24(ang_corr),
        .held_df_q16(held_df), .obs_ready(obs_ready), .bias_q32(bias_q32),
        .dbg_ca_q24(d_ca), .dbg_sa_q24(d_sa), .dbg_cp_q24(d_cp), .dbg_sp_q24(d_sp),
        .dbg_s3_q30(d_s3)
    );

    hrg_five_analog_plant #(.N(26)) plant();

    integer i, j, fh, fo_drv, fo_frm, x, y, rx, ry, cx, cy, tick, sl;
    integer core_events, out_events, adc_bad, dac_bad, off_bad;
    integer addr_i, val_i, rc;
    logic on_d, on_s, ov;
    logic signed [31:0] last_x, last_y;
    logic signed [63:0] cap_ix, cap_iy, cap_qx, cap_qy, cap_ang;

    task automatic load_def12_table(input string path, input bit bank, input integer count);
        integer f, k, a, b;
        begin
            f = $fopen(path, "r"); if (!f) $fatal(1, "No DEF12 table");
            for (k = 0; k < count; k = k + 1) begin
                if ($fscanf(f, "%d %d", a, b) != 2) $fatal(1, "Bad DEF12 table");
                def12_cfg[190:160] = {1'b1, 1'b0, bank, k[11:0], a[15:0]}; #1 clk = 1; #1 clk = 0;
                def12_cfg[190:160] = {1'b1, 1'b1, bank, k[11:0], b[15:0]}; #1 clk = 1; #1 clk = 0;
            end
            def12_cfg[190:160] = 31'd0;
            $fclose(f);
        end
    endtask

    initial begin
        plant.read_model("tdm_shared.plant");
        plant.dac_step = 1.0 / 4096.0;
        plant.adc_step = 2.0 / 65536.0;
        plant.adc_min  = -1.0;
        plant.adc_max  = 1.0 - plant.adc_step;

        fh = $fopen("tdm_shared.cfg", "r");
        for (i = 0; i < 38; i = i + 1)
            if ($fscanf(fh, "%d", coeff[i]) != 1) $fatal(1, "Bad cfg");
        $fclose(fh);
        for (i = 0; i < 16; i = i + 1) begin
            det[64*i +: 64] = coeff[i];
            drv[64*i +: 64] = coeff[16 + i];
        end

        fh = $fopen("dynamic.txt", "r");
        for (i = 0; i < 10; i = i + 1) begin
            if ($fscanf(fh, "%d", j) != 1) $fatal(1, "Bad dynamic gain");
            def12_cfg[16*i +: 16] = j[15:0];
        end
        $fclose(fh);
        load_def12_table("rtl_lut_q12.txt", 0, 4096);
        load_def12_table("taps.txt", 1, 800);

        // 装载 hrg_obs_split_q24 全部 43 个定点标定参数（含 addr=42 lin_trend_en=1）
        fh = $fopen("obs75_cfg.txt", "r");
        if (!fh) $fatal(1, "No obs75_cfg.txt");
        while (!$feof(fh)) begin
            rc = $fscanf(fh, "%d %d\n", addr_i, val_i);
            if (rc == 2) begin
                obs_cfg_we    = 1'b1;
                obs_cfg_addr  = addr_i[5:0];
                obs_cfg_wdata = val_i;
                #1 clk = 1; #1 clk = 0;
            end
        end
        obs_cfg_we = 1'b0;
        $fclose(fh);

        fo_drv = $fopen("soc_drive_trace.txt", "w");
        fo_frm = $fopen("soc_frame_trace.txt", "w");
        #1 reset_n = 1'b1; #1;

        core_events = 0; out_events = 0; adc_bad = 0; dac_bad = 0; off_bad = 0;
        // 运行 160,800 拍以完整排空第 50 帧的 Stokes+观测融合 592 拍尾延迟（期间不触发第 51 帧发布）
        for (tick = 0; tick < 160800; tick = tick + 1) begin
            sl = tick % 3200;
            on_d = drive; on_s = sense;
            if (drive !== (sl < 800) || sense !== (sl >= 1200 && sl < 2800) ||
                valid !== (sl >= 2000 && sl < 2800)) $fatal(1, "Slot timing mismatch");
            plant.acquire(valid, x, y, ov);
            adc_x = x; adc_y = y; adc_overrange = ov;
            if (ov) adc_bad = adc_bad + 1;
            #1;
            rx = dut.u_core.raw_x;
            ry = dut.u_core.raw_y;
            cx = dut.u_core.g_def12.drive.corr_x;
            cy = dut.u_core.g_def12.drive.corr_y;
            last_x = dut.u_core.g_def12.drive.ef.z1_x;
            last_y = dut.u_core.g_def12.drive.ef.z1_y;
            #1 clk = 1; #1;
            if ($isunknown({dx, dy, lost, clip, core_pub, angle_ok, out_pub}) || lost)
                $fatal(1, "Invalid output at tick %0d", tick);
            if (clip) dac_bad = dac_bad + 1;
            if (!on_d && ({dx, dy, clip} !== 25'd0 ||
                last_x !== dut.u_core.g_def12.drive.ef.z1_x ||
                last_y !== dut.u_core.g_def12.drive.ef.z1_y))
                off_bad = off_bad + 1;
            if (on_d && tick < 32000) begin
                $fdisplay(fo_drv, "%0d %0d %0d %0d %0d %0d %0d %0d %0d",
                    tick, rx, ry, cx, cy,
                    $signed(dx), $signed(dy),
                    $signed(dut.u_core.g_def12.drive.ef.z1_x), $signed(dut.u_core.g_def12.drive.ef.z1_y));
            end
            if (core_pub && angle_ok) begin
                core_events = core_events + 1;
                cap_ix  = dut.ix_w;
                cap_iy  = dut.iy_w;
                cap_qx  = dut.qx_w;
                cap_qy  = dut.qy_w;
                cap_ang = ang_raw;
            end
            if (out_pub) begin
                out_events = out_events + 1;
                $fdisplay(fo_frm, "%0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d %0d",
                    out_events,
                    $signed(cap_ix), $signed(cap_iy), $signed(cap_qx), $signed(cap_qy),
                    $signed(d_ca), $signed(d_sa), $signed(d_cp), $signed(d_sp), $signed(d_s3),
                    $signed(held_df), obs_ready, $signed(bias_q32),
                    $signed(cap_ang), $signed(ang_corr));
            end
            plant.advance(on_d, on_s, $signed(dx), $signed(dy));
            clk = 0; #1;
        end
        $fclose(fo_drv);
        $fclose(fo_frm);
        if (core_events < 48 || out_events != core_events || adc_bad || dac_bad || off_bad)
            $fatal(1, "core=%0d out=%0d adc=%0d dac=%0d off=%0d", core_events, out_events, adc_bad, dac_bad, off_bad);
        $display("WA_TOP75_PASS ticks=%0d core_events=%0d out_events=%0d", tick, core_events, out_events);
        $finish;
    end
endmodule
