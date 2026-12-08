`timescale 1ns/1ps
// 第74号可综合定点观测与互补融合 RTL 检验台 (tb_hrg_obs_split_q24.sv)。
// 校验 4 组完整真实闭环场景（共 81,600 帧）：
//   1. 可观测复现角 36.5625° (50->55 mHz 阶跃, 干净参考)
//   2. 盲角 9.375° (50->55 mHz 阶跃, 独立差相参考接管)
//   3. 复现角 36.5625° + 参考单点缺测故障注入 (drop)
//   4. 复现角 36.5625° + 参考 5 mrad 隐蔽小跳变故障注入 (stealth_5mrad)
// 逐帧比对 held_df_q16、ready_out、bias_q32、iq_valid_dbg、ref_use_dbg，要求全部零差。
module tb_hrg_obs_split_q24;
    reg clk = 1'b0;
    always #91.912 clk = ~clk; // 5.44 MHz 物理采样时钟 (周期 183.824 ns)

    reg               reset_n;
    reg               cfg_we;
    reg        [5:0]  cfg_addr;
    reg signed [31:0] cfg_wdata;
    reg               frame_valid;
    reg signed [25:0] ca_q24, sa_q24, c2a_q24, s2a_q24, cp_q24, sp_q24;
    reg signed [31:0] s3_q30;
    reg signed [23:0] ref_df_q16;
    reg               ref_valid;

    wire              out_valid;
    wire signed [23:0] held_df_q16;
    wire              ready_out;
    wire signed [31:0] bias_q32;
    wire              iq_valid_dbg;
    wire              ref_use_dbg;

    hrg_obs_split_q24 dut (
        .clk(clk), .reset_n(reset_n),
        .cfg_we(cfg_we), .cfg_addr(cfg_addr), .cfg_wdata(cfg_wdata),
        .frame_valid(frame_valid),
        .ca_q24(ca_q24), .sa_q24(sa_q24), .c2a_q24(c2a_q24), .s2a_q24(s2a_q24),
        .cp_q24(cp_q24), .sp_q24(sp_q24), .s3_q30(s3_q30),
        .ref_df_q16(ref_df_q16), .ref_valid(ref_valid),
        .out_valid(out_valid), .held_df_q16(held_df_q16),
        .ready_out(ready_out), .bias_q32(bias_q32),
        .iq_valid_dbg(iq_valid_dbg), .ref_use_dbg(ref_use_dbg)
    );

    integer fd_cfg, fd_vec, rc;
    integer addr_i, val_i;
    integer sc_id, frame_i;
    integer in_ca, in_sa, in_c2a, in_s2a, in_cp, in_sp, in_s3, in_ref_df, in_ref_v;
    integer exp_held, exp_ready, exp_bias, exp_iqv, exp_refu;
    integer total_frames, held_err, ready_err, bias_err, dbg_err, max_cycles;
    integer cyc;
    integer prev_sc;

    initial begin
        reset_n = 1'b0; cfg_we = 1'b0; cfg_addr = 6'd0; cfg_wdata = 32'sd0;
        frame_valid = 1'b0;
        ca_q24 = 0; sa_q24 = 0; c2a_q24 = 0; s2a_q24 = 0; cp_q24 = 0; sp_q24 = 0;
        s3_q30 = 0; ref_df_q16 = 0; ref_valid = 0;
        total_frames = 0; held_err = 0; ready_err = 0; bias_err = 0; dbg_err = 0;
        max_cycles = 0; prev_sc = -1;

        repeat (3) @(negedge clk);

        // 1. 复位期装载全部 42 个定点标定参数寄存器
        fd_cfg = $fopen("rtl74_cfg.txt", "r");
        if (fd_cfg == 0) begin
            $display("ERROR: cannot open rtl74_cfg.txt");
            $finish(2);
        end
        while (!$feof(fd_cfg)) begin
            rc = $fscanf(fd_cfg, "%d %d\n", addr_i, val_i);
            if (rc == 2) begin
                @(negedge clk);
                cfg_we    = 1'b1;
                cfg_addr  = addr_i[5:0];
                cfg_wdata = val_i;
            end
        end
        $fclose(fd_cfg);
        @(negedge clk);
        cfg_we = 1'b0;

        // 2. 逐场景、逐帧注入真实闭环定点向量并严格逐比特比对
        fd_vec = $fopen("rtl74_vec.txt", "r");
        if (fd_vec == 0) begin
            $display("ERROR: cannot open rtl74_vec.txt");
            $finish(2);
        end
        while (!$feof(fd_vec)) begin
            rc = $fscanf(fd_vec, "%d %d %d %d %d %d %d %d %d %d %d %d %d %d %d %d\n",
                sc_id, frame_i, in_ca, in_sa, in_c2a, in_s2a, in_cp, in_sp, in_s3,
                in_ref_df, in_ref_v, exp_held, exp_ready, exp_bias, exp_iqv, exp_refu);
            if (rc == 16) begin
                if (sc_id != prev_sc) begin
                    // 场景切换：脉冲复位状态缓冲（标定参数保持不变）
                    @(negedge clk);
                    reset_n = 1'b0;
                    repeat (2) @(negedge clk);
                    reset_n = 1'b1;
                    @(negedge clk);
                    prev_sc = sc_id;
                end
                ca_q24     = in_ca;
                sa_q24     = in_sa;
                c2a_q24    = in_c2a;
                s2a_q24    = in_s2a;
                cp_q24     = in_cp;
                sp_q24     = in_sp;
                s3_q30     = in_s3;
                ref_df_q16 = in_ref_df;
                ref_valid  = in_ref_v[0];
                frame_valid = 1'b1;
                @(negedge clk);
                frame_valid = 1'b0;

                cyc = 0;
                while (!out_valid && cyc < 500) begin
                    @(negedge clk);
                    cyc = cyc + 1;
                end
                if (!out_valid) begin
                    $display("TIMEOUT sc=%0d frame=%0d", sc_id, frame_i);
                    $finish(2);
                end
                if (cyc > max_cycles) max_cycles = cyc;

                total_frames = total_frames + 1;
                if ($signed(held_df_q16) !== exp_held) begin
                    if (held_err < 10) $display("HELD_MISMATCH sc=%0d f=%0d got=%0d exp=%0d", sc_id, frame_i, $signed(held_df_q16), exp_held);
                    held_err = held_err + 1;
                end
                if (ready_out !== exp_ready[0]) begin
                    if (ready_err < 10) $display("READY_MISMATCH sc=%0d f=%0d got=%0d exp=%0d", sc_id, frame_i, ready_out, exp_ready);
                    ready_err = ready_err + 1;
                end
                if ($signed(bias_q32) !== exp_bias) begin
                    if (bias_err < 10) $display("BIAS_MISMATCH sc=%0d f=%0d got=%0d exp=%0d", sc_id, frame_i, $signed(bias_q32), exp_bias);
                    bias_err = bias_err + 1;
                end
                if ((iq_valid_dbg !== exp_iqv[0]) || (ref_use_dbg !== exp_refu[0])) begin
                    if (dbg_err < 10) $display("DBG_MISMATCH sc=%0d f=%0d got=(%0d,%0d) exp=(%0d,%0d)", sc_id, frame_i, iq_valid_dbg, ref_use_dbg, exp_iqv, exp_refu);
                    dbg_err = dbg_err + 1;
                end
            end
        end
        $fclose(fd_vec);

        $display("RTL74_SUMMARY frames=%0d held_err=%0d ready_err=%0d bias_err=%0d dbg_err=%0d max_cycles=%0d",
            total_frames, held_err, ready_err, bias_err, dbg_err, max_cycles);
        if (held_err == 0 && ready_err == 0 && bias_err == 0 && dbg_err == 0 && total_frames > 0)
            $display("RTL74_PASS");
        else
            $display("RTL74_FAIL");
        $finish;
    end
endmodule
