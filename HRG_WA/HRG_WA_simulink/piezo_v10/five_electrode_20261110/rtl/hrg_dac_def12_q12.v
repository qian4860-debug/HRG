`timescale 1ns/1ps
// =============================================================================
// 模块名：hrg_dac_def12_q12
// 职责：面向五电极分时全角压电陀螺的可综合 12 位纯整数 Q12 动态感知带通误差反馈
//       DAC 调制器（D-EF12），可直接衔接 hrg_five_digital.v 的 Q24 伏特驱动命令端口。
// 关键数学与硬件约定：
//   1. 标度自然对齐：12 位 1 Vpp DAC 步长 lsb = 2^-12 V，因此 Q24 伏特（1 count = 2^-24 V）
//      与 Q12-LSB（1 count = 2^-12 LSB12）严格 1:1 等价，无需任何额外缩放乘法。
//   2. 跨窗相位连续冻结：仅在 drive_on == 1（每帧 800 拍）推进二阶误差状态 z1/z2，
//      关断窗（2,400 拍，精确 3 个 6.8 kHz 载波周期）时钟门控冻结 z1/z2，且输出强制归零。
//   3. 零通用乘法器带通零点：a = 2 - 2^-14 - 2^-20 采用纯有符号算术右移实现
//      ah = (z1 <<< 1) - (z1 >>> 14) - (z1 >>> 20)，与 MATLAB floor(h/2^k) 逐比特等价。
//   4. 独立开环静态 + 动态标定：内置双轴 4096x16-bit 静态 INL 查表（由外部独立台架写入）
//      与 4 个 Q12 动态建立寄存器（上升/下降 gamma 与预加重 ginv），在每帧驱动窗首拍自动
//      复位动态历史 y_prev/q_prev/seg_prev = 0（对应模拟 DAC 从 0 V 关断态切入）。
//   5. 吞吐与延迟：组合预测 + 1 拍输出寄存，目标周期183.8 ns，实际时序需布局布线后核验。
// =============================================================================
module hrg_dac_def12_q12 (
    input  wire               clk,
    input  wire               reset_n,
    input  wire               drive_on,          // 驱动窗口使能（帧内 slot 0..799 为 1）
    input  wire signed [31:0] raw_x_q24,         // X 轴驱动命令（Q24 伏特 == Q12-LSB12）
    input  wire signed [31:0] raw_y_q24,         // Y 轴驱动命令（Q24 伏特 == Q12-LSB12）

    // 模式使能与独立离线动态阶跃标定寄存器（单位：Q12，1.0 对应 4096）
    input  wire               cal_en,            // 1 = 启用静态 INL 查表预失真
    input  wire               dyn_en,            // 1 = 启用非对称 RC 动态建立误差反馈
    input  wire               glitch_cal_en,     // 1 = 启用 64 码主进位段毛刺补偿
    input  wire signed [15:0] gamma_rise_x_q12,
    input  wire signed [15:0] gamma_fall_x_q12,
    input  wire signed [15:0] ginv_rise_x_q12,
    input  wire signed [15:0] ginv_fall_x_q12,
    input  wire signed [15:0] glitch_x_q12,
    input  wire signed [15:0] gamma_rise_y_q12,
    input  wire signed [15:0] gamma_fall_y_q12,
    input  wire signed [15:0] ginv_rise_y_q12,
    input  wire signed [15:0] ginv_fall_y_q12,
    input  wire signed [15:0] glitch_y_q12,

    // 独立离线静态标定 LUT 写端口（addr = code + 2048，0..4095；data 为 Q12 静态 INL）
    input  wire               lut_we,
    input  wire               lut_ch,            // 0 = X 轴，1 = Y 轴
    input  wire        [11:0] lut_addr,
    input  wire signed [15:0] lut_wdata,

    // 12 位有符号物理 DAC 驱动码与状态监测输出
    output reg  signed [11:0] dac_x,
    output reg  signed [11:0] dac_y,
    output reg                dac_clip,
    output wire signed [31:0] dbg_z1_x,
    output wire signed [31:0] dbg_z1_y
);
    // 静态 INL 查表存储器（4096 x 16-bit / 轴，双轴原始容量共16 KiB，实际资源由综合报告确定）
    reg signed [15:0] lut_x [0:4095];
    reg signed [15:0] lut_y [0:4095];

    // 跨窗冻结二阶带通误差寄存器与帧内动态历史寄存器
    reg               drive_on_d;
    reg signed [31:0] z1_x, z2_x, y_prev_x;
    reg signed [31:0] z1_y, z2_y, y_prev_y;
    reg signed [11:0] q_prev_x, q_prev_y;
    reg signed [7:0]  seg_prev_x, seg_prev_y;

    assign dbg_z1_x = z1_x;
    assign dbg_z1_y = z1_y;

    // 驱动窗首拍检测：drive_on 由 0 跳变至 1 时自动归零帧内动态历史
    wire drive_start = drive_on && !drive_on_d;

    // --- 通用有符号饱和至 12 位码域 [-2048, 2047] ---
    function signed [11:0] sat12;
        input signed [31:0] val;
        begin
            if (val < -32'sd2048)
                sat12 = -12'sd2048;
            else if (val > 32'sd2047)
                sat12 = 12'sd2047;
            else
                sat12 = val[11:0];
        end
    endfunction

    function check_clip12;
        input signed [31:0] val;
        begin
            check_clip12 = (val < -32'sd2048) || (val > 32'sd2047);
        end
    endfunction

    // ==================== X 轴纯整数 Q12 组合计算路径 ====================
    wire signed [31:0] yp_x       = drive_start ? 32'sd0 : y_prev_x;
    wire signed [11:0] qp_x       = drive_start ? 12'sd0 : q_prev_x;
    wire signed [7:0]  sp_x       = drive_start ? 8'sd0  : seg_prev_x;
    wire signed [31:0] ah_x       = (z1_x <<< 1) - (z1_x >>> 14) - (z1_x >>> 20);
    wire signed [31:0] w_x        = raw_x_q24 + ah_x - z2_x;
    wire signed [31:0] du_est_x   = w_x - yp_x;
    wire signed [15:0] ginv_x     = (du_est_x >= 32'sd0) ? ginv_rise_x_q12 : ginv_fall_x_q12;
    wire signed [47:0] pre_mul_x  = $signed(du_est_x) * $signed(ginv_x);
    wire signed [31:0] pre_add_x  = pre_mul_x >>> 12;
    wire signed [31:0] w_pre_x    = dyn_en ? (w_x + pre_add_x) : w_x;
    wire signed [31:0] q0_raw_x   = (w_pre_x + 32'sd2048) >>> 12;
    wire signed [11:0] q0_x       = sat12(q0_raw_x);
    wire        [11:0] idx0_x     = q0_x + 12'd2048;
    wire signed [31:0] d0_x       = cal_en ? {{16{lut_x[idx0_x][15]}}, lut_x[idx0_x]} : 32'sd0;
    wire signed [31:0] q_raw_x    = cal_en ? ((w_pre_x - d0_x + 32'sd2048) >>> 12) : q0_raw_x;
    wire               clip_x     = check_clip12(q_raw_x);
    wire signed [11:0] q_x        = sat12(q_raw_x);
    wire        [11:0] idx1_x     = q_x + 12'd2048;
    wire signed [31:0] d1_x       = cal_en ? {{16{lut_x[idx1_x][15]}}, lut_x[idx1_x]} : 32'sd0;
    wire signed [31:0] yhat_x     = ({{20{q_x[11]}}, q_x} <<< 12) + d1_x;
    wire signed [31:0] dy_x       = yhat_x - yp_x;
    wire signed [15:0] gdir_x     = (dy_x >= 32'sd0) ? gamma_rise_x_q12 : gamma_fall_x_q12;
    wire signed [47:0] dyn_mul_x  = $signed(dy_x) * $signed(gdir_x);
    wire signed [31:0] dyn_sub_x  = dyn_mul_x >>> 12;
    wire signed [31:0] u_dyn_x    = dyn_en ? (yhat_x - dyn_sub_x) : yhat_x;
    wire signed [7:0]  seg_n_x    = q_x >>> 6;
    wire signed [31:0] gl_ext_x   = {{16{glitch_x_q12[15]}}, glitch_x_q12};
    wire signed [31:0] gl_add_x   = (glitch_cal_en && (seg_n_x != sp_x)) ?
                                    ((q_x > qp_x) ? gl_ext_x : ((q_x < qp_x) ? -gl_ext_x : 32'sd0)) : 32'sd0;
    wire signed [31:0] u_eff_x    = u_dyn_x + gl_add_x;
    wire signed [31:0] z1_next_x  = w_x - u_eff_x;

    // ==================== Y 轴纯整数 Q12 组合计算路径 ====================
    wire signed [31:0] yp_y       = drive_start ? 32'sd0 : y_prev_y;
    wire signed [11:0] qp_y       = drive_start ? 12'sd0 : q_prev_y;
    wire signed [7:0]  sp_y       = drive_start ? 8'sd0  : seg_prev_y;
    wire signed [31:0] ah_y       = (z1_y <<< 1) - (z1_y >>> 14) - (z1_y >>> 20);
    wire signed [31:0] w_y        = raw_y_q24 + ah_y - z2_y;
    wire signed [31:0] du_est_y   = w_y - yp_y;
    wire signed [15:0] ginv_y     = (du_est_y >= 32'sd0) ? ginv_rise_y_q12 : ginv_fall_y_q12;
    wire signed [47:0] pre_mul_y  = $signed(du_est_y) * $signed(ginv_y);
    wire signed [31:0] pre_add_y  = pre_mul_y >>> 12;
    wire signed [31:0] w_pre_y    = dyn_en ? (w_y + pre_add_y) : w_y;
    wire signed [31:0] q0_raw_y   = (w_pre_y + 32'sd2048) >>> 12;
    wire signed [11:0] q0_y       = sat12(q0_raw_y);
    wire        [11:0] idx0_y     = q0_y + 12'd2048;
    wire signed [31:0] d0_y       = cal_en ? {{16{lut_y[idx0_y][15]}}, lut_y[idx0_y]} : 32'sd0;
    wire signed [31:0] q_raw_y    = cal_en ? ((w_pre_y - d0_y + 32'sd2048) >>> 12) : q0_raw_y;
    wire               clip_y     = check_clip12(q_raw_y);
    wire signed [11:0] q_y        = sat12(q_raw_y);
    wire        [11:0] idx1_y     = q_y + 12'd2048;
    wire signed [31:0] d1_y       = cal_en ? {{16{lut_y[idx1_y][15]}}, lut_y[idx1_y]} : 32'sd0;
    wire signed [31:0] yhat_y     = ({{20{q_y[11]}}, q_y} <<< 12) + d1_y;
    wire signed [31:0] dy_y       = yhat_y - yp_y;
    wire signed [15:0] gdir_y     = (dy_y >= 32'sd0) ? gamma_rise_y_q12 : gamma_fall_y_q12;
    wire signed [47:0] dyn_mul_y  = $signed(dy_y) * $signed(gdir_y);
    wire signed [31:0] dyn_sub_y  = dyn_mul_y >>> 12;
    wire signed [31:0] u_dyn_y    = dyn_en ? (yhat_y - dyn_sub_y) : yhat_y;
    wire signed [7:0]  seg_n_y    = q_y >>> 6;
    wire signed [31:0] gl_ext_y   = {{16{glitch_y_q12[15]}}, glitch_y_q12};
    wire signed [31:0] gl_add_y   = (glitch_cal_en && (seg_n_y != sp_y)) ?
                                    ((q_y > qp_y) ? gl_ext_y : ((q_y < qp_y) ? -gl_ext_y : 32'sd0)) : 32'sd0;
    wire signed [31:0] u_eff_y    = u_dyn_y + gl_add_y;
    wire signed [31:0] z1_next_y  = w_y - u_eff_y;

    // ==================== 时序逻辑（LUT 写入 + 驱动门控状态推进） ====================
    // 标定表独立于复位状态寄存器。整机在复位期间同步装载，单模块仍可在空闲期写入。
    always @(posedge clk) begin
        if (lut_we) begin
            if (!lut_ch) lut_x[lut_addr] <= lut_wdata;
            else lut_y[lut_addr] <= lut_wdata;
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            drive_on_d <= 1'b0;
            z1_x       <= 32'sd0;
            z2_x       <= 32'sd0;
            y_prev_x   <= 32'sd0;
            q_prev_x   <= 12'sd0;
            seg_prev_x <= 8'sd0;
            z1_y       <= 32'sd0;
            z2_y       <= 32'sd0;
            y_prev_y   <= 32'sd0;
            q_prev_y   <= 12'sd0;
            seg_prev_y <= 8'sd0;
            dac_x      <= 12'sd0;
            dac_y      <= 12'sd0;
            dac_clip   <= 1'b0;
        end else begin
            drive_on_d <= drive_on;

            if (drive_on) begin
                z2_x       <= z1_x;
                z1_x       <= z1_next_x;
                y_prev_x   <= yhat_x;
                q_prev_x   <= q_x;
                seg_prev_x <= seg_n_x;

                z2_y       <= z1_y;
                z1_y       <= z1_next_y;
                y_prev_y   <= yhat_y;
                q_prev_y   <= q_y;
                seg_prev_y <= seg_n_y;

                dac_x      <= q_x;
                dac_y      <= q_y;
                dac_clip   <= clip_x || clip_y;
            end else begin
                // 关断窗（2,400 拍）：冻结 z1/z2 跨帧状态，输出 DAC 归零
                dac_x      <= 12'sd0;
                dac_y      <= 12'sd0;
                dac_clip   <= 1'b0;
            end
        end
    end
endmodule
