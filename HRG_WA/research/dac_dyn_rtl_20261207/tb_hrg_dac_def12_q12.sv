`timescale 1ns/1ps
// =============================================================================
// 测试平台：tb_hrg_dac_def12_q12
// 职责：使用 Vivado 2025.1 xsim 对可综合模块 hrg_dac_def12_q12.v 执行 50 帧完整
//       分时闭环回放（40,000 活跃驱动拍 + 120,000 真实关断拍 = 160,000 时钟周期），
//       逐拍比对 X/Y 12 位输出码及内部 Q12 误差寄存器 z1_x/z1_y，并验证关断窗内
//       施加干扰输入时状态完全冻结、输出恒为零。结果写入 timing71_rtl_score.json。
// =============================================================================
module tb_hrg_dac_def12_q12;
    reg               clk = 1'b0;
    reg               reset_n = 1'b0;
    reg               drive_on = 1'b0;
    reg signed [31:0] raw_x_q24 = 32'sd0;
    reg signed [31:0] raw_y_q24 = 32'sd0;

    reg               cal_en = 1'b1;
    reg               dyn_en = 1'b1;
    reg               glitch_cal_en = 1'b1;
    reg signed [15:0] gamma_rise_x_q12 = 16'sd0;
    reg signed [15:0] gamma_fall_x_q12 = 16'sd0;
    reg signed [15:0] ginv_rise_x_q12  = 16'sd0;
    reg signed [15:0] ginv_fall_x_q12  = 16'sd0;
    reg signed [15:0] glitch_x_q12     = 16'sd0;
    reg signed [15:0] gamma_rise_y_q12 = 16'sd0;
    reg signed [15:0] gamma_fall_y_q12 = 16'sd0;
    reg signed [15:0] ginv_rise_y_q12  = 16'sd0;
    reg signed [15:0] ginv_fall_y_q12  = 16'sd0;
    reg signed [15:0] glitch_y_q12     = 16'sd0;

    reg               lut_we = 1'b0;
    reg               lut_ch = 1'b0;
    reg        [11:0] lut_addr = 12'd0;
    reg signed [15:0] lut_wdata = 16'sd0;

    wire signed [11:0] dac_x;
    wire signed [11:0] dac_y;
    wire               dac_clip;
    wire signed [31:0] dbg_z1_x;
    wire signed [31:0] dbg_z1_y;

    hrg_dac_def12_q12 dut (
        .clk              (clk),
        .reset_n          (reset_n),
        .drive_on         (drive_on),
        .raw_x_q24        (raw_x_q24),
        .raw_y_q24        (raw_y_q24),
        .cal_en           (cal_en),
        .dyn_en           (dyn_en),
        .glitch_cal_en    (glitch_cal_en),
        .gamma_rise_x_q12 (gamma_rise_x_q12),
        .gamma_fall_x_q12 (gamma_fall_x_q12),
        .ginv_rise_x_q12  (ginv_rise_x_q12),
        .ginv_fall_x_q12  (ginv_fall_x_q12),
        .glitch_x_q12     (glitch_x_q12),
        .gamma_rise_y_q12 (gamma_rise_y_q12),
        .gamma_fall_y_q12 (gamma_fall_y_q12),
        .ginv_rise_y_q12  (ginv_rise_y_q12),
        .ginv_fall_y_q12  (ginv_fall_y_q12),
        .glitch_y_q12     (glitch_y_q12),
        .lut_we           (lut_we),
        .lut_ch           (lut_ch),
        .lut_addr         (lut_addr),
        .lut_wdata        (lut_wdata),
        .dac_x            (dac_x),
        .dac_y            (dac_y),
        .dac_clip         (dac_clip),
        .dbg_z1_x         (dbg_z1_x),
        .dbg_z1_y         (dbg_z1_y)
    );

    always #5 clk = ~clk;

    integer fd_lut, fd_vec, fd_cfg, fd_out;
    integer i, fr, tick, rc;
    integer dx_val, dy_val;
    integer vx_in, vy_in, exp_qx, exp_qy, exp_z1x, exp_z1y;
    integer gRx, gRy, gFx, gFy, giRx, giRy, giFx, giFy, glx, gly;
    integer active_checked, off_checked, code_mismatches, state_mismatches, off_violations;
    reg signed [31:0] frozen_z1x, frozen_z1y;

    initial begin
        active_checked   = 0;
        off_checked      = 0;
        code_mismatches  = 0;
        state_mismatches = 0;
        off_violations   = 0;

        // 1. 读取由 MATLAB 导出的独立标定动态参数配置
        fd_cfg = $fopen("rtl_cfg_scalars.txt", "r");
        if (fd_cfg == 0) begin
            $display("ERROR: cannot open rtl_cfg_scalars.txt");
            $fatal(1);
        end
        rc = $fscanf(fd_cfg, "%d %d %d %d %d %d %d %d %d %d\n",
                     gRx, gRy, gFx, gFy, giRx, giRy, giFx, giFy, glx, gly);
        $fclose(fd_cfg);
        if (rc != 10) begin
            $display("ERROR: malformed rtl_cfg_scalars.txt");
            $fatal(1);
        end
        gamma_rise_x_q12 = gRx[15:0];
        gamma_rise_y_q12 = gRy[15:0];
        gamma_fall_x_q12 = gFx[15:0];
        gamma_fall_y_q12 = gFy[15:0];
        ginv_rise_x_q12  = giRx[15:0];
        ginv_rise_y_q12  = giRy[15:0];
        ginv_fall_x_q12  = giFx[15:0];
        ginv_fall_y_q12  = giFy[15:0];
        glitch_x_q12     = glx[15:0];
        glitch_y_q12     = gly[15:0];

        // 2. 复位并经同步写口写入 4096 x 2 独立静态标定 LUT
        reset_n = 1'b0;
        repeat (4) @(posedge clk);
        reset_n = 1'b1;
        @(posedge clk);

        fd_lut = $fopen("rtl_lut_q12.txt", "r");
        if (fd_lut == 0) begin
            $display("ERROR: cannot open rtl_lut_q12.txt");
            $fatal(1);
        end
        for (i = 0; i < 4096; i = i + 1) begin
            rc = $fscanf(fd_lut, "%d %d\n", dx_val, dy_val);
            if (rc != 2) $fatal(1);
            @(negedge clk);
            lut_we    = 1'b1;
            lut_ch    = 1'b0;
            lut_addr  = i[11:0];
            lut_wdata = dx_val[15:0];
            @(posedge clk);
            @(negedge clk);
            lut_ch    = 1'b1;
            lut_addr  = i[11:0];
            lut_wdata = dy_val[15:0];
            @(posedge clk);
        end
        @(negedge clk);
        lut_we = 1'b0;
        $fclose(fd_lut);

        // 3. 回放 50 帧真实分时闭环（每帧 800 活跃拍 + 2400 关断拍）
        fd_vec = $fopen("rtl_vec_50frames.txt", "r");
        if (fd_vec == 0) begin
            $display("ERROR: cannot open rtl_vec_50frames.txt");
            $fatal(1);
        end
        for (fr = 0; fr < 50; fr = fr + 1) begin
            // 活跃驱动窗：800 拍
            for (tick = 0; tick < 800; tick = tick + 1) begin
                rc = $fscanf(fd_vec, "%d %d %d %d %d %d\n",
                             vx_in, vy_in, exp_qx, exp_qy, exp_z1x, exp_z1y);
                if (rc != 6) $fatal(1);
                @(negedge clk);
                drive_on  = 1'b1;
                raw_x_q24 = vx_in;
                raw_y_q24 = vy_in;
                @(posedge clk);
                #1;
                active_checked = active_checked + 1;
                if (dac_x !== exp_qx[11:0] || dac_y !== exp_qy[11:0]) begin
                    if (code_mismatches < 10)
                        $display("CODE MISMATCH fr=%0d tick=%0d: got (%0d,%0d) exp (%0d,%0d)",
                                 fr, tick, dac_x, dac_y, exp_qx, exp_qy);
                    code_mismatches = code_mismatches + 1;
                end
                if (dbg_z1_x !== exp_z1x || dbg_z1_y !== exp_z1y) begin
                    if (state_mismatches < 10)
                        $display("STATE MISMATCH fr=%0d tick=%0d: got (%0d,%0d) exp (%0d,%0d)",
                                 fr, tick, dbg_z1_x, dbg_z1_y, exp_z1x, exp_z1y);
                    state_mismatches = state_mismatches + 1;
                end
            end

            // 关断窗：2,400 拍，故意在输入口注入剧烈扰动，断言输出恒零且 z1 完全冻结
            frozen_z1x = dbg_z1_x;
            frozen_z1y = dbg_z1_y;
            for (tick = 0; tick < 2400; tick = tick + 1) begin
                @(negedge clk);
                drive_on  = 1'b0;
                raw_x_q24 = (tick[0] ? 32'sd5000000 : -32'sd5000000);
                raw_y_q24 = (tick[0] ? -32'sd4000000 : 32'sd4000000);
                @(posedge clk);
                #1;
                off_checked = off_checked + 1;
                if (dac_x !== 12'sd0 || dac_y !== 12'sd0 || dac_clip !== 1'b0 ||
                    dbg_z1_x !== frozen_z1x || dbg_z1_y !== frozen_z1y) begin
                    off_violations = off_violations + 1;
                end
            end
        end
        $fclose(fd_vec);

        $display("RTL_VERIFY_DONE active=%0d off=%0d code_err=%0d state_err=%0d off_err=%0d",
                 active_checked, off_checked, code_mismatches, state_mismatches, off_violations);

        fd_out = $fopen("timing71_rtl_score.json", "w");
        $fwrite(fd_out, "{\n");
        $fwrite(fd_out, "  \"simulator\": \"Vivado 2025.1 xsim\",\n");
        $fwrite(fd_out, "  \"module\": \"hrg_dac_def12_q12\",\n");
        $fwrite(fd_out, "  \"frames\": 50,\n");
        $fwrite(fd_out, "  \"active_ticks_checked\": %0d,\n", active_checked);
        $fwrite(fd_out, "  \"active_axis_samples_checked\": %0d,\n", active_checked * 2);
        $fwrite(fd_out, "  \"off_ticks_checked\": %0d,\n", off_checked);
        $fwrite(fd_out, "  \"code_mismatches\": %0d,\n", code_mismatches);
        $fwrite(fd_out, "  \"state_mismatches\": %0d,\n", state_mismatches);
        $fwrite(fd_out, "  \"off_window_violations\": %0d,\n", off_violations);
        $fwrite(fd_out, "  \"passed\": %s\n", (code_mismatches == 0 && state_mismatches == 0 && off_violations == 0) ? "true" : "false");
        $fwrite(fd_out, "}\n");
        $fclose(fd_out);

        if (code_mismatches != 0 || state_mismatches != 0 || off_violations != 0)
            $fatal(1);
        $finish;
    end
endmodule
