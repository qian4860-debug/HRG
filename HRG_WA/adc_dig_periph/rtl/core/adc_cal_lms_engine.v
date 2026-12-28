// ============================================================================
// B3: 2-Stage Pipelined Unbiased Pure-Shift Dual-Speed Sign-LMS Engine
//     Stage A: ehp2_r <= sub_q - 2*sub_d1 + sub_d2 (breaks critical path!)
//     Stage B: alpha[n+1] = alpha[n] + mu_a * sgn(ehp2_r) * d_use_d1 * I_gate
//              W_S1[n+1]  = W_S1[n]  - mu_g * clip(ehp2_r) * pn_g_d1 * I_gate
//     6-bit gear-shifting: coarse (k_base - 6) for 16k -> fine (k_base).
// ============================================================================
module adc_cal_lms_engine #(
    parameter CHIP_ID = 0
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               sw_rst,
    input  wire               in_valid,
    input  wire signed [25:0] sub_q,
    input  wire signed [1:0]  pn_g_use,
    input  wire signed [6:0]  d_use,
    input  wire               cfg_cal_bg_en,
    input  wire               cfg_cal_freeze,
    input  wire               cfg_cal_gear_fast,
    input  wire [3:0]         cfg_mu_shift,
    input  wire               w1_load_en,
    input  wire signed [23:0] w1_load_q8,
    input  wire               alpha_load_en,
    input  wire signed [15:0] alpha_load_q14,
    output reg  signed [31:0] alpha_q16,
    output reg  signed [31:0] w1_q16,
    output reg  [15:0]        cal_count,
    output reg                cal_converged
);
    localparam signed [31:0] W1_INIT = (CHIP_ID == 1) ? 32'sd111536128 : 32'sd72548352;
    localparam signed [28:0] GATE_Q8 = (CHIP_ID == 1) ? 29'sd4194304   : 29'sd1048576;

    function signed [32:0] trunc_shift;
        input signed [32:0] v;
        input [4:0] sh;
        begin
            if (sh == 5'd0)
                trunc_shift = v;
            else if (v >= 33'sd0)
                trunc_shift = v >>> sh;
            else
                trunc_shift = -((-v) >>> sh);
        end
    endfunction

    function signed [31:0] sat32;
        input signed [32:0] v;
        begin
            if (v > 33'sd2147483647)       sat32 = 32'sd2147483647;
            else if (v < -33'sd2147483648) sat32 = -32'sd2147483648;
            else                           sat32 = v[31:0];
        end
    endfunction

    // Stage A registers (pre-filter)
    reg signed [25:0] sub_d1, sub_d2;
    reg signed [28:0] ehp2_r;
    reg               ehp2_v;
    reg [1:0]         seen_cnt;
    reg signed [6:0]  d_use_d1;
    reg signed [1:0]  pn_g_d1;
    reg [15:0]        cal_quiet;

    wire signed [28:0] sub0_e = {{3{sub_q[25]}},  sub_q};
    wire signed [28:0] sub1_e = {{2{sub_d1[25]}}, sub_d1, 1'b0};
    wire signed [28:0] sub2_e = {{3{sub_d2[25]}}, sub_d2};
    wire signed [28:0] ehp2_next = (sub0_e - sub1_e) + sub2_e;

    // Stage B combinational (runs off registered ehp2_r -> ~4 ns critical path!)
    wire [4:0] k_base = 5'd8 + {1'b0, cfg_mu_shift};
    wire [4:0] k_gear = (cfg_cal_gear_fast && (cal_count < 16'd16384)) ?
                        ((k_base > 5'd14) ? (k_base - 5'd6) : 5'd8) : k_base;
    wire [5:0] k_a    = {1'b0, k_gear} + 6'd3;

    wire in_gate = (ehp2_r <= GATE_Q8) && (ehp2_r >= -GATE_Q8);

    wire hp_pos = (ehp2_r > 29'sd0);
    wire hp_neg = (ehp2_r < 29'sd0);
    wire signed [32:0] d_use_ext = {{26{d_use_d1[6]}}, d_use_d1};
    wire signed [32:0] base_a = hp_pos ? d_use_ext : (hp_neg ? -d_use_ext : 33'sd0);
    wire signed [32:0] delta_a = (!in_gate || d_use_d1 == 7'sd0 || (!hp_pos && !hp_neg)) ? 33'sd0 :
                                 (k_a <= 6'd16) ? (base_a <<< (6'd16 - k_a)) :
                                                  trunc_shift(base_a, k_a[4:0] - 5'd16);

    wire signed [28:0] ec29   = (ehp2_r >  GATE_Q8) ?  GATE_Q8 :
                                (ehp2_r < -GATE_Q8) ? -GATE_Q8 : ehp2_r;
    wire signed [32:0] ec33   = {{4{ec29[28]}}, ec29};
    wire signed [32:0] base_w = (pn_g_d1 > 2'sd0) ? -ec33 : ec33;
    wire signed [32:0] delta_w = (in_gate && (pn_g_d1 != 2'sd0)) ?
                                 trunc_shift(base_w, k_gear - 5'd8) : 33'sd0;

    wire signed [32:0] next_alpha_s = {alpha_q16[31], alpha_q16} + delta_a;
    wire signed [32:0] next_w1_s    = {w1_q16[31], w1_q16}       + delta_w;

    always @(posedge clk) begin
        if (!rst_n) begin
            alpha_q16     <= 32'sd65536;
            w1_q16        <= W1_INIT;
            sub_d1        <= 26'sd0;
            sub_d2        <= 26'sd0;
            ehp2_r        <= 29'sd0;
            ehp2_v        <= 1'b0;
            seen_cnt      <= 2'd0;
            d_use_d1      <= 7'sd0;
            pn_g_d1       <= 2'sd0;
            cal_count     <= 16'd0;
            cal_quiet     <= 16'd0;
            cal_converged <= 1'b0;
        end else if (sw_rst) begin
            alpha_q16     <= 32'sd65536;
            w1_q16        <= W1_INIT;
            sub_d1        <= 26'sd0;
            sub_d2        <= 26'sd0;
            ehp2_r        <= 29'sd0;
            ehp2_v        <= 1'b0;
            seen_cnt      <= 2'd0;
            d_use_d1      <= 7'sd0;
            pn_g_d1       <= 2'sd0;
            cal_count     <= 16'd0;
            cal_quiet     <= 16'd0;
            cal_converged <= 1'b0;
        end else begin
            if (w1_load_en) begin
                w1_q16        <= {w1_load_q8, 8'd0};
                sub_d1        <= 26'sd0; sub_d2 <= 26'sd0;
                ehp2_r        <= 29'sd0; ehp2_v <= 1'b0; seen_cnt <= 2'd0;
                d_use_d1      <= 7'sd0;  pn_g_d1 <= 2'sd0;
                cal_count     <= 16'd0;  cal_quiet <= 16'd0; cal_converged <= 1'b0;
            end
            if (alpha_load_en) begin
                alpha_q16     <= {{14{alpha_load_q14[15]}}, alpha_load_q14, 2'b00};
                sub_d1        <= 26'sd0; sub_d2 <= 26'sd0;
                ehp2_r        <= 29'sd0; ehp2_v <= 1'b0; seen_cnt <= 2'd0;
                d_use_d1      <= 7'sd0;  pn_g_d1 <= 2'sd0;
                cal_count     <= 16'd0;  cal_quiet <= 16'd0; cal_converged <= 1'b0;
            end

            if (!w1_load_en && !alpha_load_en && in_valid) begin
                // Stage B: commit update using previous-cycle registered ehp2_r
                if (cfg_cal_bg_en && cfg_cal_freeze) begin
                    cal_converged <= 1'b1;
                end else if (cfg_cal_bg_en && !cfg_cal_freeze && ehp2_v) begin
                    if (delta_a != 33'sd0)
                        alpha_q16 <= sat32(next_alpha_s);
                    if (delta_w != 33'sd0)
                        w1_q16    <= sat32(next_w1_s);
                    if (cal_count != 16'hFFFF)
                        cal_count <= cal_count + 16'd1;
                    if (delta_a <= 33'sd1 && delta_a >= -33'sd1 &&
                        delta_w <= 33'sd1 && delta_w >= -33'sd1) begin
                        if (cal_quiet >= 16'd2047)
                            cal_converged <= 1'b1;
                        else
                            cal_quiet <= cal_quiet + 16'd1;
                    end else begin
                        cal_quiet <= 16'd0;
                    end
                end

                // Stage A: compute & register ehp2 for next valid cycle
                sub_d2   <= sub_d1;
                sub_d1   <= sub_q;
                ehp2_r   <= ehp2_next;
                ehp2_v   <= (seen_cnt >= 2'd2);
                d_use_d1 <= d_use;
                pn_g_d1  <= pn_g_use;
                if (seen_cnt < 2'd2)
                    seen_cnt <= seen_cnt + 2'd1;
            end
        end
    end
endmodule
