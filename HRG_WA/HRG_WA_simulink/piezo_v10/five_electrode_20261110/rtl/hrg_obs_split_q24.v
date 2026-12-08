`timescale 1ns/1ps
// 第74号可综合定点观测与互补融合模块 (hrg_obs_split_q24.v, v2 资源极简架构)。
// 功能：
//   1. 纯整数实现 9 项物理最小 (4θ, 2φ) 二维交叉基与三结点霍纳静止偏置率 (Q32 rad/s)；
//   2. 408 帧同步 BRAM 循环缓冲 I/Q(S3) 因果滑窗频差估计 (Q16 mHz 相对 50 mHz 偏移)；
//   3. 基于局部 Fisher 信息软锥加权与双源新息故障剔除的盲角互补融合；
//   4. 816 位完整性保护环缓门控（异常仅保持积分、连续 816 帧可信才恢复发布）。
// 硬件优化：
//   - 全模块显式共享 1 个有符号 34x34 乘法器 + 1 个 64 位串行恢复除法器（零浮点、零组合除法）；
//   - 408x64 滑窗缓冲采用独立同步读写块（无异步复位）以自动推断 1 块 BRAM，消除 26k 触发器膨胀；
//   - 1700 Hz 帧率下每帧仅耗 ~190 拍（占 5.44 MHz 3200 拍预算的 5.9%）。
module hrg_obs_split_q24 #(
    parameter integer IQ_WIDTH    = 408,
    parameter integer GUARD_WIDTH = 816
) (
    input  wire               clk,
    input  wire               reset_n,
    // 复位期间 (reset_n==0) 标定参数写口 (共 42 个 32 位寄存器)
    input  wire               cfg_we,
    input  wire        [5:0]  cfg_addr,
    input  wire signed [31:0] cfg_wdata,
    // 逐帧输入 (1700 Hz 脉冲 frame_valid 触发一次计算)
    input  wire               frame_valid,
    input  wire signed [25:0] ca_q24,
    input  wire signed [25:0] sa_q24,
    input  wire signed [25:0] c2a_q24,
    input  wire signed [25:0] s2a_q24,
    input  wire signed [25:0] cp_q24,
    input  wire signed [25:0] sp_q24,
    input  wire signed [31:0] s3_q30,
    input  wire signed [23:0] ref_df_q16,
    input  wire               ref_valid,
    // 逐帧输出
    output reg                out_valid,
    output reg  signed [23:0] held_df_q16,
    output reg                ready_out,
    output reg  signed [31:0] bias_q32,
    output reg                iq_valid_dbg,
    output reg                ref_use_dbg
);
    localparam signed [31:0] UNITY_Q24    = 32'sd16777216;
    localparam signed [31:0] DF_BOUND_Q16 = 32'sd393216;   // 6.0 mHz in Q16
    localparam [31:0]        J_REF_Q16    = 32'd65536;     // 归一化参考 Fisher 权重

    // 标定参数寄存器组（仅复位期写入）
    reg signed [31:0] w_s3_50    [0:4];
    reg signed [31:0] w_s3_slope [0:4];
    reg signed [31:0] w_b0       [0:8];
    reg signed [31:0] w_b1       [0:8];
    reg signed [31:0] w_b2       [0:8];
    reg        [31:0] thr_lo;
    reg        [31:0] inv_thr_lo_q40;
    reg        [31:0] inv_peak_den_q40;
    reg        [31:0] c_iq_ratio_q16;
    reg        [31:0] gate_q16;

    always @(posedge clk) begin
        if (!reset_n && cfg_we) begin
            if      (cfg_addr < 6'd5)   w_s3_50[cfg_addr]            <= cfg_wdata;
            else if (cfg_addr < 6'd10)  w_s3_slope[cfg_addr - 6'd5]  <= cfg_wdata;
            else if (cfg_addr < 6'd19)  w_b0[cfg_addr - 6'd10]       <= cfg_wdata;
            else if (cfg_addr < 6'd28)  w_b1[cfg_addr - 6'd19]       <= cfg_wdata;
            else if (cfg_addr < 6'd37)  w_b2[cfg_addr - 6'd28]       <= cfg_wdata;
            else if (cfg_addr == 6'd37) thr_lo                       <= cfg_wdata[31:0];
            else if (cfg_addr == 6'd38) inv_thr_lo_q40               <= cfg_wdata[31:0];
            else if (cfg_addr == 6'd39) inv_peak_den_q40             <= cfg_wdata[31:0];
            else if (cfg_addr == 6'd40) c_iq_ratio_q16               <= cfg_wdata[31:0];
            else if (cfg_addr == 6'd41) gate_q16                     <= cfg_wdata[31:0];
        end
    end

    // ========== 同步读写循环缓冲存储器（自动推断 BRAM / LUTRAM，无异步复位） ==========
    (* ram_style = "block" *) reg [63:0] ring408_mem [0:IQ_WIDTH-1];
    reg [63:0] ring408_dout;
    reg        ring408_we;
    reg [63:0] ring408_din;
    reg [8:0]  ptr408;

    always @(posedge clk) begin
        if (ring408_we) ring408_mem[ptr408] <= ring408_din;
        ring408_dout <= ring408_mem[ptr408];
    end

    (* ram_style = "distributed" *) reg val_ring_mem [0:GUARD_WIDTH-1];
    reg       val_ring_dout;
    reg       val_ring_we;
    reg       val_ring_din;
    reg [9:0] ptr816;

    always @(posedge clk) begin
        if (val_ring_we) val_ring_mem[ptr816] <= val_ring_din;
        val_ring_dout <= val_ring_mem[ptr816];
    end

    // 滑窗计数与累加状态
    reg        [9:0]  cnt408;
    reg        [10:0] cnt816;
    reg        [10:0] good_cnt816;
    reg signed [47:0] num_sum;
    reg signed [47:0] den_sum;

    // 帧内锁存与中间状态
    reg signed [31:0] xv [0:8];
    reg signed [31:0] cp_lat, sp_lat, s3_lat;
    reg signed [31:0] ref_df_lat;
    reg               ref_v_lat;
    reg signed [47:0] acc0, acc1;
    reg signed [31:0] df_iq_q16, df_fused_q16;
    reg               iq_valid_r, ref_use_r;
    reg        [31:0] j_iq_r, j_tot_r;
    reg        [15:0] alpha_q12, snorm_q12, fish_tmp_q12;
    reg        [47:0] abs_den_r;
    reg signed [63:0] fnum_acc;
    reg signed [47:0] b0_acc, b1_acc, b2_acc;

    // 共享 64 位串行恢复除法器
    reg        [63:0] div_dividend;
    reg        [63:0] div_divisor;
    reg        [63:0] div_rem;
    reg        [63:0] div_quot;
    reg        [6:0]  div_cnt;
    reg               div_neg;
    reg               div_for_fusion;

    // FSM 状态编码
    localparam [4:0]
        S_IDLE     = 5'd0,
        S_BASIS    = 5'd1,
        S_S3_NOM   = 5'd2,
        S_S3_SLP   = 5'd3,
        S_RING     = 5'd4,
        S_DIV1_ST  = 5'd5,
        S_DIV_RUN  = 5'd6,
        S_F_ALPHA  = 5'd7,
        S_F_SNORM  = 5'd8,
        S_F_SQ     = 5'd9,
        S_F_ASQ    = 5'd10,
        S_F_JIQ    = 5'd11,
        S_F_NUM_IQ = 5'd12,
        S_F_NUM_RF = 5'd13,
        S_GUARD    = 5'd14,
        S_B0DOT    = 5'd15,
        S_B1DOT    = 5'd16,
        S_B2DOT    = 5'd17,
        S_HORNER1  = 5'd18,
        S_HORNER2  = 5'd19,
        S_DONE     = 5'd20;

    reg [4:0] state;
    reg [3:0] step_idx;

    // ========== 全模块唯一显式共享有符号 34x34 -> 68 位乘法器 ==========
    reg  signed [33:0] mul_a;
    reg  signed [33:0] mul_b;
    wire signed [67:0] mul_p = mul_a * mul_b;

    always @(*) begin
        mul_a = 34'sd0;
        mul_b = 34'sd0;
        case (state)
            S_BASIS: begin
                mul_a = (step_idx < 4'd2) ? {{2{xv[1][31]}}, xv[1]} : {{2{xv[2][31]}}, xv[2]};
                mul_b = (step_idx[0] == 1'b0) ? {{2{cp_lat[31]}}, cp_lat} : {{2{sp_lat[31]}}, sp_lat};
            end
            S_S3_NOM: begin
                mul_a = {{2{xv[step_idx][31]}}, xv[step_idx]};
                mul_b = {{2{w_s3_50[step_idx][31]}}, w_s3_50[step_idx]};
            end
            S_S3_SLP: begin
                mul_a = {{2{xv[step_idx][31]}}, xv[step_idx]};
                mul_b = {{2{w_s3_slope[step_idx][31]}}, w_s3_slope[step_idx]};
            end
            S_F_ALPHA: begin
                mul_a = {2'b00, abs_den_r[31:0] - thr_lo};
                mul_b = {2'b00, inv_thr_lo_q40};
            end
            S_F_SNORM: begin
                mul_a = {2'b00, abs_den_r[31:0]};
                mul_b = {2'b00, inv_peak_den_q40};
            end
            S_F_SQ: begin
                mul_a = {18'd0, snorm_q12};
                mul_b = {18'd0, snorm_q12};
            end
            S_F_ASQ: begin
                mul_a = {18'd0, alpha_q12};
                mul_b = {18'd0, fish_tmp_q12};
            end
            S_F_JIQ: begin
                mul_a = {18'd0, fish_tmp_q12};
                mul_b = {2'b00, c_iq_ratio_q16};
            end
            S_F_NUM_IQ: begin
                mul_a = {2'b00, j_iq_r};
                mul_b = {{2{df_iq_q16[31]}}, df_iq_q16};
            end
            S_F_NUM_RF: begin
                mul_a = {2'b00, J_REF_Q16};
                mul_b = {{2{ref_df_lat[31]}}, ref_df_lat};
            end
            S_B0DOT: begin
                mul_a = {{2{xv[step_idx][31]}}, xv[step_idx]};
                mul_b = {{2{w_b0[step_idx][31]}}, w_b0[step_idx]};
            end
            S_B1DOT: begin
                mul_a = {{2{xv[step_idx][31]}}, xv[step_idx]};
                mul_b = {{2{w_b1[step_idx][31]}}, w_b1[step_idx]};
            end
            S_B2DOT: begin
                mul_a = {{2{xv[step_idx][31]}}, xv[step_idx]};
                mul_b = {{2{w_b2[step_idx][31]}}, w_b2[step_idx]};
            end
            S_HORNER1: begin
                mul_a = {{10{held_df_q16[23]}}, held_df_q16};
                mul_b = {{2{b2_acc[31]}}, b2_acc[31:0]};
            end
            S_HORNER2: begin
                mul_a = {{10{held_df_q16[23]}}, held_df_q16};
                mul_b = {{2{b1_acc[31]}}, b1_acc[31:0]};
            end
            default: begin
                mul_a = 34'sd0;
                mul_b = 34'sd0;
            end
        endcase
    end

    // 组合临时信号
    reg signed [31:0] res_c, slope_c, old_res_c, old_slope_c;
    reg        [47:0] abs_num_c, abs_den_c;
    reg        [63:0] next_rem_c, quot_final_c;
    reg signed [31:0] div_q_c, diff_in_c, abs_in_c;
    reg               ref_raw_c, ref_use_c, trusted_c, old_v_c;
    reg        [10:0] next_good_c;
    reg        [63:0] u_sh_c;
    reg signed [63:0] fnum_tot_c;
    reg        [31:0] j_tot_c;
    reg signed [47:0] horner_sum_c;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state          <= S_IDLE;
            step_idx       <= 4'd0;
            ptr408         <= 9'd0;
            cnt408         <= 10'd0;
            ptr816         <= 10'd0;
            cnt816         <= 11'd0;
            good_cnt816    <= 11'd0;
            num_sum        <= 48'sd0;
            den_sum        <= 48'sd0;
            ring408_we     <= 1'b0;
            ring408_din    <= 64'd0;
            val_ring_we    <= 1'b0;
            val_ring_din   <= 1'b0;
            out_valid      <= 1'b0;
            held_df_q16    <= 24'sd0;
            ready_out      <= 1'b0;
            bias_q32       <= 32'sd0;
            iq_valid_dbg   <= 1'b0;
            ref_use_dbg    <= 1'b0;
            df_iq_q16      <= 32'sd0;
            df_fused_q16   <= 32'sd0;
            iq_valid_r     <= 1'b0;
            ref_use_r      <= 1'b0;
            j_iq_r         <= 32'd0;
            j_tot_r        <= 32'd0;
            div_cnt        <= 7'd0;
            div_for_fusion <= 1'b0;
            abs_den_r      <= 48'd0;
        end else begin
            out_valid   <= 1'b0;
            ring408_we  <= 1'b0;
            val_ring_we <= 1'b0;
            case (state)
                S_IDLE: begin
                    if (frame_valid) begin
                        xv[0]      <= UNITY_Q24;
                        xv[1]      <= {{6{ca_q24[25]}},  ca_q24};
                        xv[2]      <= {{6{sa_q24[25]}},  sa_q24};
                        xv[3]      <= {{6{c2a_q24[25]}}, c2a_q24};
                        xv[4]      <= {{6{s2a_q24[25]}}, s2a_q24};
                        cp_lat     <= {{6{cp_q24[25]}},  cp_q24};
                        sp_lat     <= {{6{sp_q24[25]}},  sp_q24};
                        s3_lat     <= s3_q30;
                        ref_df_lat <= {{8{ref_df_q16[23]}}, ref_df_q16};
                        ref_v_lat  <= ref_valid;
                        step_idx   <= 4'd0;
                        state      <= S_BASIS;
                    end
                end

                // 4 拍共享乘法计算 ca*cp, ca*sp, sa*cp, sa*sp (此时 ring408_dout 已在后台完成 ptr408 同步读!)
                S_BASIS: begin
                    xv[5 + step_idx] <= (mul_p + 68'sd8388608) >>> 24;
                    if (step_idx == 4'd3) begin
                        acc0     <= 48'sd0;
                        step_idx <= 4'd0;
                        state    <= S_S3_NOM;
                    end else begin
                        step_idx <= step_idx + 4'd1;
                    end
                end

                // 5 拍计算 nom_s3 (Q30)
                S_S3_NOM: begin
                    acc0 <= acc0 + ((mul_p + 68'sd8388608) >>> 24);
                    if (step_idx == 4'd4) begin
                        acc1     <= 48'sd0;
                        step_idx <= 4'd0;
                        state    <= S_S3_SLP;
                    end else begin
                        step_idx <= step_idx + 4'd1;
                    end
                end

                // 5 拍计算 slope_s3 (Q30/mHz)
                S_S3_SLP: begin
                    acc1 <= acc1 + ((mul_p + 68'sd8388608) >>> 24);
                    if (step_idx == 4'd4) state <= S_RING;
                    else step_idx <= step_idx + 4'd1;
                end

                // 更新 408 帧同步 BRAM 环缓与因果滑窗和（ring408_dout 已提前稳定就绪）
                S_RING: begin
                    res_c       = s3_lat - acc0[31:0];
                    slope_c     = acc1[31:0];
                    old_res_c   = (cnt408 < IQ_WIDTH) ? 32'sd0 : ring408_dout[31:0];
                    old_slope_c = (cnt408 < IQ_WIDTH) ? 32'sd0 : ring408_dout[63:32];
                    ring408_we  <= 1'b1;
                    ring408_din <= {slope_c, res_c};
                    num_sum     <= num_sum + {{16{res_c[31]}}, res_c} - {{16{old_res_c[31]}}, old_res_c};
                    den_sum     <= den_sum + {{16{slope_c[31]}}, slope_c} - {{16{old_slope_c[31]}}, old_slope_c};
                    if (cnt408 < IQ_WIDTH) cnt408 <= cnt408 + 10'd1;
                    state <= S_DIV1_ST;
                end

                // 推进 ptr408（让下帧同步读自动对准新地址）并启动除法 1
                S_DIV1_ST: begin
                    if (ptr408 == IQ_WIDTH - 1) ptr408 <= 9'd0;
                    else ptr408 <= ptr408 + 9'd1;
                    abs_num_c = num_sum[47] ? (-num_sum) : num_sum;
                    abs_den_c = den_sum[47] ? (-den_sum) : den_sum;
                    abs_den_r <= abs_den_c;
                    if ((cnt408 == IQ_WIDTH) && (abs_den_c >= {16'd0, thr_lo})) begin
                        div_dividend   <= {abs_num_c, 16'd0};
                        div_divisor    <= {16'd0, abs_den_c};
                        div_rem        <= 64'd0;
                        div_quot       <= 64'd0;
                        div_cnt        <= 7'd64;
                        div_neg        <= num_sum[47] ^ den_sum[47];
                        div_for_fusion <= 1'b0;
                        state          <= S_DIV_RUN;
                    end else begin
                        df_iq_q16  <= 32'sd0;
                        iq_valid_r <= 1'b0;
                        state      <= S_F_ALPHA;
                    end
                end

                // 64 拍串行恢复除法器（Div1 与 Div2 共用）
                S_DIV_RUN: begin
                    next_rem_c = {div_rem[62:0], div_dividend[63]};
                    if (next_rem_c >= div_divisor) begin
                        div_rem  <= next_rem_c - div_divisor;
                        div_quot <= {div_quot[62:0], 1'b1};
                    end else begin
                        div_rem  <= next_rem_c;
                        div_quot <= {div_quot[62:0], 1'b0};
                    end
                    div_dividend <= {div_dividend[62:0], 1'b0};
                    if (div_cnt == 7'd1) begin
                        quot_final_c = (next_rem_c >= div_divisor) ? {div_quot[62:0], 1'b1} : {div_quot[62:0], 1'b0};
                        if (quot_final_c > 64'd2147483647) div_q_c = div_neg ? -32'sd2147483647 : 32'sd2147483647;
                        else div_q_c = div_neg ? -$signed(quot_final_c[31:0]) : $signed(quot_final_c[31:0]);
                        if (!div_for_fusion) begin
                            df_iq_q16  <= div_q_c;
                            iq_valid_r <= (div_q_c >= -DF_BOUND_Q16) && (div_q_c <= DF_BOUND_Q16);
                            state      <= S_F_ALPHA;
                        end else begin
                            df_fused_q16 <= div_q_c;
                            state        <= S_GUARD;
                        end
                    end else begin
                        div_cnt <= div_cnt - 7'd1;
                    end
                end

                // Fisher 软锥与归一化权重顺序共享 1 乘法器 (5 拍)
                S_F_ALPHA: begin
                    if (!iq_valid_r || (abs_den_r <= {16'd0, thr_lo})) begin
                        alpha_q12 <= 16'd0;
                    end else if (abs_den_r >= {15'd0, thr_lo, 1'b0}) begin
                        alpha_q12 <= 16'd4096;
                    end else begin
                        u_sh_c = mul_p[63:0] >> 28;
                        alpha_q12 <= (u_sh_c > 64'd4096) ? 16'd4096 : u_sh_c[15:0];
                    end
                    state <= S_F_SNORM;
                end

                S_F_SNORM: begin
                    if (!iq_valid_r) begin
                        snorm_q12 <= 16'd0;
                    end else begin
                        u_sh_c = mul_p[63:0] >> 28;
                        snorm_q12 <= (u_sh_c > 64'd4096) ? 16'd4096 : u_sh_c[15:0];
                    end
                    state <= S_F_SQ;
                end

                S_F_SQ: begin
                    fish_tmp_q12 <= mul_p[27:12]; // (snorm^2) >> 12
                    state        <= S_F_ASQ;
                end

                S_F_ASQ: begin
                    fish_tmp_q12 <= mul_p[27:12]; // (alpha * snorm^2) >> 24
                    state        <= S_F_JIQ;
                end

                S_F_JIQ: begin
                    j_iq_r <= iq_valid_r ? mul_p[43:12] : 32'd0;
                    ref_raw_c = ref_v_lat && (ref_df_lat >= -DF_BOUND_Q16) && (ref_df_lat <= DF_BOUND_Q16);
                    diff_in_c = ref_df_lat - df_iq_q16;
                    abs_in_c  = diff_in_c[31] ? (-diff_in_c) : diff_in_c;
                    ref_use_c = ref_raw_c && (!iq_valid_r || ($unsigned(abs_in_c) <= gate_q16));
                    ref_use_r <= ref_use_c;
                    state     <= S_F_NUM_IQ;
                end

                S_F_NUM_IQ: begin
                    fnum_acc <= iq_valid_r ? mul_p[63:0] : 64'sd0;
                    state    <= S_F_NUM_RF;
                end

                S_F_NUM_RF: begin
                    fnum_tot_c = fnum_acc + (ref_use_r ? mul_p[63:0] : 64'sd0);
                    j_tot_c    = j_iq_r + (ref_use_r ? J_REF_Q16 : 32'd0);
                    j_tot_r   <= j_tot_c;
                    if (j_tot_c > 32'd0) begin
                        div_dividend   <= fnum_tot_c[63] ? (-fnum_tot_c) : fnum_tot_c;
                        div_divisor    <= {32'd0, j_tot_c};
                        div_rem        <= 64'd0;
                        div_quot       <= 64'd0;
                        div_cnt        <= 7'd64;
                        div_neg        <= fnum_tot_c[63];
                        div_for_fusion <= 1'b1;
                        state          <= S_DIV_RUN;
                    end else begin
                        df_fused_q16 <= 32'sd0;
                        state        <= S_GUARD;
                    end
                end

                // 816 帧完整性保护环缓更新（val_ring_dout 已提前同步读就绪）
                S_GUARD: begin
                    trusted_c = (j_tot_r > 32'd0) && (df_fused_q16 >= -DF_BOUND_Q16) && (df_fused_q16 <= DF_BOUND_Q16);
                    if (trusted_c) held_df_q16 <= df_fused_q16[23:0];
                    old_v_c      = (cnt816 < GUARD_WIDTH) ? 1'b0 : val_ring_dout;
                    val_ring_we  <= 1'b1;
                    val_ring_din <= trusted_c;
                    next_good_c  = good_cnt816 + {10'd0, trusted_c} - {10'd0, old_v_c};
                    good_cnt816  <= next_good_c;
                    if (cnt816 < GUARD_WIDTH) cnt816 <= cnt816 + 11'd1;
                    ready_out    <= (next_good_c == GUARD_WIDTH);
                    iq_valid_dbg <= iq_valid_r;
                    ref_use_dbg  <= ref_use_r;
                    b0_acc       <= 48'sd0;
                    b1_acc       <= 48'sd0;
                    b2_acc       <= 48'sd0;
                    step_idx     <= 4'd0;
                    state        <= S_B0DOT;
                end

                // 27 拍顺序共享乘法完成 9 项 2D 偏置向量点积 (首拍顺带推进 ptr816 供下帧同步读)
                S_B0DOT: begin
                    if (step_idx == 4'd0) begin
                        if (ptr816 == GUARD_WIDTH - 1) ptr816 <= 10'd0;
                        else ptr816 <= ptr816 + 10'd1;
                    end
                    b0_acc <= b0_acc + ((mul_p + 68'sd8388608) >>> 24);
                    if (step_idx == 4'd8) begin step_idx <= 4'd0; state <= S_B1DOT; end
                    else step_idx <= step_idx + 4'd1;
                end

                S_B1DOT: begin
                    b1_acc <= b1_acc + ((mul_p + 68'sd8388608) >>> 24);
                    if (step_idx == 4'd8) begin step_idx <= 4'd0; state <= S_B2DOT; end
                    else step_idx <= step_idx + 4'd1;
                end

                S_B2DOT: begin
                    b2_acc <= b2_acc + ((mul_p + 68'sd8388608) >>> 24);
                    if (step_idx == 4'd8) state <= S_HORNER1;
                    else step_idx <= step_idx + 4'd1;
                end

                // 霍纳二次插值
                S_HORNER1: begin
                    b1_acc <= b1_acc + ((mul_p + 68'sd32768) >>> 16);
                    state  <= S_HORNER2;
                end

                S_HORNER2: begin
                    horner_sum_c = b0_acc + ((mul_p + 68'sd32768) >>> 16);
                    bias_q32     <= horner_sum_c[31:0];
                    state        <= S_DONE;
                end

                S_DONE: begin
                    out_valid <= 1'b1;
                    state     <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
