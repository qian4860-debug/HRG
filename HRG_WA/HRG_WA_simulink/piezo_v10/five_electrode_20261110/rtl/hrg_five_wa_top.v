`timescale 1ns/1ps
// 第75/76号单芯片全角陀螺统一数字后端顶层 (hrg_five_wa_top.v, v2 支持 FPGA 可上板多拍串行核 + 首因 PRL + 直接 2φ 角度纹波补偿)。
// 完整集成四大可综合数字子系统（全程零浮点、零额外 CORDIC）：
//   1. 核心核（USE_SERIAL_CORE=1 默认启用第76号 FPGA 收敛多拍串行核 hrg_five_tdm_core；=0 兼容历史 hrg_five_digital）；
//   2. 零 CORDIC 代数 Stokes 归一化提取器: 直接从 (ix, iy, qx, qy) 通过单共享乘法/开方/除法器生成
//      (cos a, sin a, cos 2a, sin 2a, cos 2φ, sin 2φ) 与 S3 (Q30)；
//   3. hrg_obs_split_q24 v4: 2D (4θ,2φ) 偏置 + 零斜坡滞后/箱式 Fisher 盲角互补融合 + 直接 2φ 角度纹波 ang_ripple_q32；
//   4. 严格因果 Q40/Q24 偏置积分与校正方位角输出 (angle_corr = raw - ang_ripple - sum_{0..k-1} bias/1700)。
module hrg_five_wa_top #(
    parameter integer TDM             = 1,
    parameter integer ADC_BITS        = 16,
    parameter integer DAC_BITS        = 12,
    parameter integer ADC_LATENCY     = 5,
    parameter integer DAC_DIVISOR     = 1,
    parameter integer USE_DEF12       = 1,
    parameter integer USE_SERIAL_CORE = 1
) (
    input  wire                        clk,
    input  wire                        reset_n,
    // ADC 接口
    input  wire signed [ADC_BITS-1:0]  adc_x,
    input  wire signed [ADC_BITS-1:0]  adc_y,
    input  wire                        adc_overrange,
    // 主数字核配置
    input  wire [1023:0]               detect_matrix,
    input  wire [1023:0]               drive_matrix,
    input  wire signed [63:0]          minimum_energy,
    input  wire signed [63:0]          minimum_linearity,
    input  wire signed [63:0]          intrinsic_damping,
    input  wire signed [63:0]          agc_gain,
    input  wire signed [63:0]          quadrature_gain,
    input  wire signed [63:0]          angle_scale,
    input  wire [31:0]                 seed_ticks,
    input  wire [255:0]                seed_command,
    input  wire [190:0]                def12_config,
    // 观测融合模块配置与独立差相参考输入
    input  wire                        obs_cfg_we,
    input  wire [5:0]                  obs_cfg_addr,
    input  wire signed [31:0]          obs_cfg_wdata,
    input  wire signed [23:0]          ref_df_q16,
    input  wire                        ref_valid,
    // DAC 与物理开关输出
    output wire                        drive_on,
    output wire                        sense_on,
    output wire                        sample_valid,
    output wire signed [DAC_BITS-1:0]  dac_x,
    output wire signed [DAC_BITS-1:0]  dac_y,
    output wire                        dac_clip,
    // 主核原始发布与统一校正发布输出
    output wire                        core_published,
    output wire                        angle_valid,
    output wire                        tracking_lost,
    output wire signed [63:0]          angle_raw_q24,
    output reg                         out_published,
    output reg  signed [63:0]          angle_corr_q24,
    output wire signed [23:0]          held_df_q16,
    output wire                        obs_ready,
    output wire signed [31:0]          bias_q32,
    output wire signed [31:0]          ang_ripple_q32,
    // 诊断输出（供整机 xsim 零差核对）
    output reg  signed [25:0]          dbg_ca_q24,
    output reg  signed [25:0]          dbg_sa_q24,
    output reg  signed [25:0]          dbg_cp_q24,
    output reg  signed [25:0]          dbg_sp_q24,
    output reg  signed [31:0]          dbg_s3_q30,
    output wire signed [31:0]          dbg_phi_lead_q24
);
    // round(2^32 / 1700) = 2,526,451 (bias_q32 * INV_1700_Q32 >>> 24 = bias/1700 in Q40 rad)
    localparam signed [31:0] INV_1700_Q32 = 32'sd2526451;

    // 复位期配置寄存器：addr=56 为 prl_en (默认 0)，addr=57 为 k_lead_q24 (默认 3591294 = 1369.97/6400 * 2^24)
    reg               prl_en_r     = 1'b0;
    reg signed [31:0] k_lead_q24_r = 32'sd3591294;
    always @(posedge clk) begin
        if (!reset_n && obs_cfg_we) begin
            if      (obs_cfg_addr == 6'd56) prl_en_r     <= obs_cfg_wdata[0];
            else if (obs_cfg_addr == 6'd57) k_lead_q24_r <= obs_cfg_wdata;
        end
    end

    wire signed [63:0] ix_w, iy_w, qx_w, qy_w;
    wire signed [31:0] dph2_filt_w;

    // 1. 实例化五电极数字核（默认启用第76号 FPGA 收敛多拍串行核；USE_SERIAL_CORE=0 兼容历史单拍核）
    generate
        if (USE_SERIAL_CORE != 0) begin : g_ser
            hrg_five_tdm_core #(
                .ADC_BITS(ADC_BITS), .DAC_BITS(DAC_BITS), .ADC_LATENCY(ADC_LATENCY)
            ) u_core (
                .clk(clk), .reset_n(reset_n),
                .adc_x(adc_x), .adc_y(adc_y), .adc_overrange(adc_overrange),
                .detect_matrix(detect_matrix), .drive_matrix(drive_matrix),
                .minimum_energy(minimum_energy), .minimum_linearity(minimum_linearity),
                .intrinsic_damping(intrinsic_damping), .agc_gain(agc_gain),
                .quadrature_gain(quadrature_gain), .angle_scale(angle_scale),
                .seed_ticks(seed_ticks), .seed_command(seed_command),
                .def12_config(def12_config),
                .prl_en(prl_en_r), .k_lead_q24(k_lead_q24_r),
                .drive_on(drive_on), .sense_on(sense_on), .sample_valid(sample_valid),
                .dac_x(dac_x), .dac_y(dac_y), .dac_clip(dac_clip),
                .published(core_published), .angle_valid(angle_valid),
                .tracking_lost(tracking_lost), .angle(angle_raw_q24),
                .ix(ix_w), .iy(iy_w), .qx(qx_w), .qy(qy_w),
                .dbg_raw_x(), .dbg_raw_y(), .dbg_corr_x(), .dbg_corr_y(),
                .dbg_z1_x(), .dbg_z1_y(), .dbg_phi_lead_q24(dbg_phi_lead_q24),
                .dph2_filt_q24(dph2_filt_w)
            );
        end else begin : g_leg
            assign dbg_phi_lead_q24 = 32'sd0;
            assign dph2_filt_w      = 32'sd0;
            hrg_five_digital #(
                .TDM(TDM), .ADC_BITS(ADC_BITS), .DAC_BITS(DAC_BITS),
                .ADC_LATENCY(ADC_LATENCY), .DAC_DIVISOR(DAC_DIVISOR), .USE_DEF12(USE_DEF12)
            ) u_core (
                .clk(clk), .reset_n(reset_n),
                .adc_x(adc_x), .adc_y(adc_y), .adc_overrange(adc_overrange),
                .detect_matrix(detect_matrix), .drive_matrix(drive_matrix),
                .minimum_energy(minimum_energy), .minimum_linearity(minimum_linearity),
                .intrinsic_damping(intrinsic_damping), .agc_gain(agc_gain),
                .quadrature_gain(quadrature_gain), .angle_scale(angle_scale),
                .seed_ticks(seed_ticks), .seed_command(seed_command),
                .drive_on(drive_on), .sense_on(sense_on), .sample_valid(sample_valid),
                .dac_x(dac_x), .dac_y(dac_y), .dac_clip(dac_clip),
                .published(core_published), .angle_valid(angle_valid),
                .tracking_lost(tracking_lost), .angle(angle_raw_q24),
                .ix(ix_w), .iy(iy_w), .qx(qx_w), .qy(qy_w),
                .def12_config(def12_config)
            );
        end
    endgenerate

    // 2. 零 CORDIC 代数 Stokes 归一化提取器 FSM
    //    从 Q24 (ix, iy, qx, qy) 纯代数算出 (ca, sa, c2a, s2a, cp, sp, s3_q30)
    localparam [4:0]
        E_IDLE    = 5'd0,
        E_M0      = 5'd1,  // ix*ix
        E_M1      = 5'd2,  // iy*iy
        E_M2      = 5'd3,  // qx*qx
        E_M3      = 5'd4,  // qy*qy
        E_M4      = 5'd5,  // ix*iy
        E_M5      = 5'd6,  // qx*qy
        E_M6      = 5'd7,  // ix*qx
        E_M7      = 5'd8,  // iy*qy
        E_M8      = 5'd9,  // ix*qy
        E_M9      = 5'd10, // iy*qx
        E_STOKES  = 5'd11, // 组合 sn, sm, d_iq, c_iq, energy, s3_num
        E_RA_SQ1  = 5'd12, // sn^2
        E_RA_SQ2  = 5'd13, // sm^2 -> start sqrt(ra)
        E_SQRT    = 5'd14, // 32 拍串行开方 (复用算 ra 与 rp)
        E_RP_SQ1  = 5'd15, // d_iq^2
        E_RP_SQ2  = 5'd16, // c_iq^2 -> start sqrt(rp)
        E_DIV_ST  = 5'd17, // 启动 5 次串行除法: ca, sa, cp, sp, s3
        E_DIV_RUN = 5'd18, // 64 拍串行除法器
        E_2A_1    = 5'd19, // ca*ca
        E_2A_2    = 5'd20, // sa*sa
        E_2A_3    = 5'd21, // ca*sa -> trigger obs_frame_valid
        E_WAIT_OB = 5'd22, // 等待 hrg_obs_split_q24 完成并更新积分
        E_INT_UPD = 5'd23;

    reg [4:0]         est;
    reg signed [31:0] r_ix, r_iy, r_qx, r_qy;
    reg signed [31:0] t_ix2, t_iy2, t_qx2, t_qy2;
    reg signed [31:0] t_ixiy, t_qxqy, t_ixqx, t_iyqy, t_ixqy, t_iyqx;
    reg signed [31:0] sn_r, sm_r, diq_r, ciq_r, energy_r, s3num_r;
    reg [63:0]        sq_acc;
    reg [31:0]        ra_r, rp_r;
    reg signed [25:0] ca_r, sa_r, c2a_r, s2a_r, cp_r, sp_r;
    reg signed [31:0] s3_r;
    reg signed [31:0] ca2_r;
    reg signed [23:0] ref_df_lat;
    reg               ref_v_lat;
    reg signed [31:0] dph2_filt_lat;
    reg               obs_frame_valid;
    wire              obs_out_valid;

    // 严格因果偏置积分寄存器 (Q40 rad)
    reg signed [63:0] bias_int_q40;
    reg signed [63:0] angle_raw_lat;
    reg signed [31:0] bias_lat;

    // 提取器内部唯一共享 32x32 乘法器
    reg  signed [31:0] em_a, em_b;
    wire signed [63:0] em_p = em_a * em_b;
    wire signed [31:0] em_q24 = (em_p + 64'sd8388608) >>> 24;

    always @(*) begin
        em_a = 32'sd0; em_b = 32'sd0;
        case (est)
            E_M0:     begin em_a = r_ix; em_b = r_ix; end
            E_M1:     begin em_a = r_iy; em_b = r_iy; end
            E_M2:     begin em_a = r_qx; em_b = r_qx; end
            E_M3:     begin em_a = r_qy; em_b = r_qy; end
            E_M4:     begin em_a = r_ix; em_b = r_iy; end
            E_M5:     begin em_a = r_qx; em_b = r_qy; end
            E_M6:     begin em_a = r_ix; em_b = r_qx; end
            E_M7:     begin em_a = r_iy; em_b = r_qy; end
            E_M8:     begin em_a = r_ix; em_b = r_qy; end
            E_M9:     begin em_a = r_iy; em_b = r_qx; end
            E_RA_SQ1: begin em_a = sn_r; em_b = sn_r; end
            E_RA_SQ2: begin em_a = sm_r; em_b = sm_r; end
            E_RP_SQ1: begin em_a = diq_r; em_b = diq_r; end
            E_RP_SQ2: begin em_a = ciq_r; em_b = ciq_r; end
            E_2A_1:   begin em_a = {{6{ca_r[25]}}, ca_r}; em_b = {{6{ca_r[25]}}, ca_r}; end
            E_2A_2:   begin em_a = {{6{sa_r[25]}}, sa_r}; em_b = {{6{sa_r[25]}}, sa_r}; end
            E_2A_3:   begin em_a = {{6{ca_r[25]}}, ca_r}; em_b = {{6{sa_r[25]}}, sa_r}; end
            E_INT_UPD:begin em_a = bias_lat; em_b = INV_1700_Q32; end
            default:  begin em_a = 32'sd0; em_b = 32'sd0; end
        endcase
    end

    // 提取器共享 64->32 位串行开方器（32 拍）
    reg [63:0] sq_rad;
    reg [63:0] sq_rem;
    reg [31:0] sq_root;
    reg [5:0]  sq_cnt;
    reg        sq_for_rp;

    // 提取器共享 64 位串行除法器（5 次归一化依次复用）
    reg [2:0]  ediv_idx; // 0:ca, 1:sa, 2:cp, 3:sp, 4:s3
    reg [63:0] ediv_num, ediv_den, ediv_rem, ediv_q;
    reg [6:0]  ediv_cnt;
    reg        ediv_neg;

    // 临时组合变量
    reg [63:0] sq_rem_next, sq_trial;
    reg [63:0] ed_rem_next, ed_q_final;
    reg signed [31:0] ed_signed;
    reg [63:0] sum_sq_c;
    reg signed [31:0] cur_num_c;
    reg [31:0] cur_den_c;
    reg [4:0]  cur_sh_c;

    // 3. 实例化第74/75/76号可综合观测与互补融合模块 (v4 含直接 2φ 角度纹波输出)
    hrg_obs_split_q24 u_obs (
        .clk(clk), .reset_n(reset_n),
        .cfg_we(obs_cfg_we), .cfg_addr(obs_cfg_addr), .cfg_wdata(obs_cfg_wdata),
        .frame_valid(obs_frame_valid),
        .ca_q24(ca_r), .sa_q24(sa_r), .c2a_q24(c2a_r), .s2a_q24(s2a_r),
        .cp_q24(cp_r), .sp_q24(sp_r), .s3_q30(s3_r),
        .ref_df_q16(ref_df_lat), .ref_valid(ref_v_lat),
        .dph2_filt_q24(dph2_filt_lat),
        .out_valid(obs_out_valid), .held_df_q16(held_df_q16),
        .ready_out(obs_ready), .bias_q32(bias_q32),
        .ang_ripple_q32(ang_ripple_q32),
        .iq_valid_dbg(), .ref_use_dbg()
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            est             <= E_IDLE;
            obs_frame_valid <= 1'b0;
            out_published   <= 1'b0;
            angle_corr_q24  <= 64'sd0;
            bias_int_q40    <= 64'sd0;
            angle_raw_lat   <= 64'sd0;
            bias_lat        <= 32'sd0;
            dph2_filt_lat   <= 32'sd0;
            dbg_ca_q24      <= 26'sd0;
            dbg_sa_q24      <= 26'sd0;
            dbg_cp_q24      <= 26'sd0;
            dbg_sp_q24      <= 26'sd0;
            dbg_s3_q30      <= 32'sd0;
            ca_r <= 26'sd0; sa_r <= 26'sd0; c2a_r <= 26'sd0; s2a_r <= 26'sd0;
            cp_r <= 26'sd0; sp_r <= 26'sd0; s3_r <= 32'sd0;
        end else begin
            obs_frame_valid <= 1'b0;
            out_published   <= 1'b0;
            case (est)
                E_IDLE: begin
                    if (core_published && angle_valid && !tracking_lost) begin
                        r_ix          <= ix_w[31:0];
                        r_iy          <= iy_w[31:0];
                        r_qx          <= qx_w[31:0];
                        r_qy          <= qy_w[31:0];
                        ref_df_lat    <= ref_df_q16;
                        ref_v_lat     <= ref_valid;
                        dph2_filt_lat <= dph2_filt_w;
                        angle_raw_lat <= angle_raw_q24;
                        est           <= E_M0;
                    end
                end

                E_M0: begin t_ix2  <= em_q24; est <= E_M1; end
                E_M1: begin t_iy2  <= em_q24; est <= E_M2; end
                E_M2: begin t_qx2  <= em_q24; est <= E_M3; end
                E_M3: begin t_qy2  <= em_q24; est <= E_M4; end
                E_M4: begin t_ixiy <= em_q24; est <= E_M5; end
                E_M5: begin t_qxqy <= em_q24; est <= E_M6; end
                E_M6: begin t_ixqx <= em_q24; est <= E_M7; end
                E_M7: begin t_iyqy <= em_q24; est <= E_M8; end
                E_M8: begin t_ixqy <= em_q24; est <= E_M9; end
                E_M9: begin t_iyqx <= em_q24; est <= E_STOKES; end

                E_STOKES: begin
                    sn_r     <= (t_ix2 + t_qx2) - (t_iy2 + t_qy2);
                    sm_r     <= (t_ixiy + t_qxqy) <<< 1;
                    diq_r    <= (t_ix2 + t_iy2) - (t_qx2 + t_qy2);
                    ciq_r    <= (t_ixqx + t_iyqy) <<< 1;
                    energy_r <= t_ix2 + t_iy2 + t_qx2 + t_qy2;
                    s3num_r  <= (t_ixqy - t_iyqx) <<< 1;
                    est      <= E_RA_SQ1;
                end

                E_RA_SQ1: begin
                    sq_acc <= em_p[63:0];
                    est    <= E_RA_SQ2;
                end

                E_RA_SQ2: begin
                    sum_sq_c  = sq_acc + em_p[63:0];
                    sq_rad    <= sum_sq_c;
                    sq_rem    <= 64'd0;
                    sq_root   <= 32'd0;
                    sq_cnt    <= 6'd32;
                    sq_for_rp <= 1'b0;
                    est       <= E_SQRT;
                end

                E_SQRT: begin
                    sq_rem_next = {sq_rem[61:0], sq_rad[63:62]};
                    sq_trial    = {30'd0, sq_root, 2'b01};
                    if (sq_rem_next >= sq_trial) begin
                        sq_rem  <= sq_rem_next - sq_trial;
                        sq_root <= {sq_root[30:0], 1'b1};
                    end else begin
                        sq_rem  <= sq_rem_next;
                        sq_root <= {sq_root[30:0], 1'b0};
                    end
                    sq_rad <= {sq_rad[61:0], 2'b00};
                    if (sq_cnt == 6'd1) begin
                        if (!sq_for_rp) begin
                            ra_r <= (sq_rem_next >= sq_trial) ? {sq_root[30:0], 1'b1} : {sq_root[30:0], 1'b0};
                            est  <= E_RP_SQ1;
                        end else begin
                            rp_r     <= (sq_rem_next >= sq_trial) ? {sq_root[30:0], 1'b1} : {sq_root[30:0], 1'b0};
                            ediv_idx <= 3'd0;
                            est      <= E_DIV_ST;
                        end
                    end else begin
                        sq_cnt <= sq_cnt - 6'd1;
                    end
                end

                E_RP_SQ1: begin
                    sq_acc <= em_p[63:0];
                    est    <= E_RP_SQ2;
                end

                E_RP_SQ2: begin
                    sum_sq_c  = sq_acc + em_p[63:0];
                    sq_rad    <= sum_sq_c;
                    sq_rem    <= 64'd0;
                    sq_root   <= 32'd0;
                    sq_cnt    <= 6'd32;
                    sq_for_rp <= 1'b1;
                    est       <= E_SQRT;
                end

                // 依次归一化 ca, sa, cp, sp (Q24) 与 s3 (Q30)
                E_DIV_ST: begin
                    case (ediv_idx)
                        3'd0: begin cur_num_c = sn_r;    cur_den_c = ra_r;            cur_sh_c = 5'd24; end
                        3'd1: begin cur_num_c = sm_r;    cur_den_c = ra_r;            cur_sh_c = 5'd24; end
                        3'd2: begin cur_num_c = diq_r;   cur_den_c = rp_r;            cur_sh_c = 5'd24; end
                        3'd3: begin cur_num_c = ciq_r;   cur_den_c = rp_r;            cur_sh_c = 5'd24; end
                        default: begin cur_num_c = s3num_r; cur_den_c = energy_r[31:0]; cur_sh_c = 5'd30; end
                    endcase
                    if (cur_den_c == 32'd0) begin
                        ediv_num <= 64'd0;
                        ediv_den <= 64'd1;
                    end else begin
                        ediv_num <= ({32'd0, (cur_num_c[31] ? (-cur_num_c) : cur_num_c)}) << cur_sh_c;
                        ediv_den <= {32'd0, cur_den_c};
                    end
                    ediv_rem <= 64'd0;
                    ediv_q   <= 64'd0;
                    ediv_cnt <= 7'd64;
                    ediv_neg <= cur_num_c[31];
                    est      <= E_DIV_RUN;
                end

                E_DIV_RUN: begin
                    ed_rem_next = {ediv_rem[62:0], ediv_num[63]};
                    if (ed_rem_next >= ediv_den) begin
                        ediv_rem <= ed_rem_next - ediv_den;
                        ediv_q   <= {ediv_q[62:0], 1'b1};
                    end else begin
                        ediv_rem <= ed_rem_next;
                        ediv_q   <= {ediv_q[62:0], 1'b0};
                    end
                    ediv_num <= {ediv_num[62:0], 1'b0};
                    if (ediv_cnt == 7'd1) begin
                        ed_q_final = (ed_rem_next >= ediv_den) ? {ediv_q[62:0], 1'b1} : {ediv_q[62:0], 1'b0};
                        ed_signed  = ediv_neg ? -$signed(ed_q_final[31:0]) : $signed(ed_q_final[31:0]);
                        case (ediv_idx)
                            3'd0: ca_r <= ed_signed[25:0];
                            3'd1: sa_r <= ed_signed[25:0];
                            3'd2: cp_r <= ed_signed[25:0];
                            3'd3: sp_r <= ed_signed[25:0];
                            default: s3_r <= ed_signed;
                        endcase
                        if (ediv_idx == 3'd4) begin
                            est <= E_2A_1;
                        end else begin
                            ediv_idx <= ediv_idx + 3'd1;
                            est      <= E_DIV_ST;
                        end
                    end else begin
                        ediv_cnt <= ediv_cnt - 7'd1;
                    end
                end

                E_2A_1: begin ca2_r <= em_q24; est <= E_2A_2; end
                E_2A_2: begin c2a_r <= ca2_r - em_q24; est <= E_2A_3; end
                E_2A_3: begin
                    s2a_r           <= em_q24 <<< 1;
                    dbg_ca_q24      <= ca_r;
                    dbg_sa_q24      <= sa_r;
                    dbg_cp_q24      <= cp_r;
                    dbg_sp_q24      <= sp_r;
                    dbg_s3_q30      <= s3_r;
                    obs_frame_valid <= 1'b1;
                    est             <= E_WAIT_OB;
                end

                E_WAIT_OB: begin
                    if (obs_out_valid) begin
                        bias_lat       <= bias_q32;
                        // 严格因果：先扣除至上一帧的偏置积分与当帧瞬时 2φ 角度纹波（拼接须显式 $signed 保证算术右移），再于下一拍累加当帧偏置
                        angle_corr_q24 <= angle_raw_lat
                                          - ($signed({{32{ang_ripple_q32[31]}}, ang_ripple_q32}) >>> 8)
                                          - (bias_int_q40 >>> 16);
                        est            <= E_INT_UPD;
                    end
                end

                E_INT_UPD: begin
                    // Q32 * Q32 -> Q64, 右移 24 位累加至 Q40 rad（供下一帧因果扣除）
                    bias_int_q40  <= bias_int_q40 + ((em_p + 64'sd8388608) >>> 24);
                    out_published <= 1'b1;
                    est           <= E_IDLE;
                end

                default: est <= E_IDLE;
            endcase
        end
    end
endmodule
