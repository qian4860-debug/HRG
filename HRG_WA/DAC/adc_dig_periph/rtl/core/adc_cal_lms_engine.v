// B3: pure-shift gated dual-speed Sign-LMS; Q16 alpha and Q16.16 W1.
module adc_cal_lms_engine #(
    parameter CHIP_ID = 0
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               in_valid,
    input  wire signed [31:0] sub_q,
    input  wire signed [4:0]  s1,
    input  wire signed [6:0]  d_use,
    input  wire               cfg_cal_bg_en,
    input  wire               cfg_cal_freeze,
    input  wire               cfg_cal_gear_fast,
    input  wire [3:0]         cfg_mu_shift,
    output reg  signed [31:0] alpha_q16,
    output reg  signed [31:0] w1_q16,
    output reg  [15:0]        cal_count,
    output reg                cal_converged
);
    localparam signed [31:0] W1_INIT = (CHIP_ID == 1) ? 32'sd111536128 : 32'sd36274176;
    localparam signed [32:0] CLIP_Q8 = (CHIP_ID == 1) ? 33'sd4194304 : 33'sd1048576;
    reg signed [32:0] basev;
    reg signed [32:0] delta_a;
    reg signed [32:0] delta_w;
    reg signed [32:0] sumv;
    reg signed [32:0] ec;
    reg signed [32:0] alpha_ext;
    reg [4:0] k;
    reg [15:0] cal_quiet;
    integer sb;
    always @(posedge clk) begin
        if (!rst_n) begin
            alpha_q16 <= 32'sd65536;
            w1_q16 <= W1_INIT;
            cal_count <= 16'd0;
            cal_converged <= 1'b0;
            cal_quiet <= 16'd0;
        end else if (in_valid) begin
            if (cfg_cal_bg_en && cfg_cal_freeze) begin
                cal_converged <= 1'b1;
            end
            if (cfg_cal_bg_en && !cfg_cal_freeze) begin
                k = {1'b0, cfg_mu_shift};
                if (cfg_cal_gear_fast && cal_count < 16'd4096) begin
                    if (cfg_mu_shift > 4'd4) k = cfg_mu_shift - 4'd4;
                    else k = 5'd4;
                end
                if (k < 5'd4) k = 5'd4;
                if (k > 5'd24) k = 5'd24;
                delta_a = 33'sd0;
                delta_w = 33'sd0;
                if (sub_q > 32'sd0) sb = 1;
                else if (sub_q < 32'sd0) sb = -1;
                else sb = 0;
                if (sb != 0 && d_use != 7'sd0) begin
                    if (sb > 0) basev = {{26{d_use[6]}}, d_use};
                    else basev = -{{26{d_use[6]}}, d_use};
                    if (k <= 5'd16)
                        delta_a = basev <<< (6'd16 - {1'b0,k});
                    else
                        delta_a = trunc_shift(basev, k - 5'd16);
                    alpha_ext = {alpha_q16[31], alpha_q16};
                    sumv = alpha_ext + delta_a;
                    if (sumv > 33'sd2147483647) alpha_q16 <= 32'sd2147483647;
                    else if (sumv < -33'sd2147483647 - 33'sd1) alpha_q16 <= -32'sd2147483647 - 32'sd1;
                    else alpha_q16 <= sumv[31:0];
                end
                if ({sub_q[31],sub_q} <= CLIP_Q8 && {sub_q[31],sub_q} >= -CLIP_Q8 &&
                    (s1 > 5'sd1 || s1 < -5'sd1)) begin
                    ec = {sub_q[31],sub_q};
                    if (ec > CLIP_Q8) ec = CLIP_Q8;
                    if (ec < -CLIP_Q8) ec = -CLIP_Q8;
                    if (s1 > 0) basev = ec;
                    else basev = -ec;
                    if (k <= 5'd8)
                        delta_w = basev <<< (5'd8 - k);
                    else
                        delta_w = trunc_shift(basev, k - 5'd8);
                    sumv = {w1_q16[31], w1_q16} + delta_w;
                    if (sumv > 33'sd2147483647) w1_q16 <= 32'sd2147483647;
                    else if (sumv < -33'sd2147483647 - 33'sd1) w1_q16 <= -32'sd2147483647 - 32'sd1;
                    else w1_q16 <= sumv[31:0];
                end
                // Saturate: letting the 16-bit status wrap would re-arm
                // gear-fast acquisition after 65536 updates.
                if (cal_count != 16'hFFFF)
                    cal_count <= cal_count + 16'd1;
                if (delta_a <= 33'sd1 && delta_a >= -33'sd1 && delta_w == 33'sd0) begin
                    if (cal_quiet >= 16'd2047) cal_converged <= 1'b1;
                    else cal_quiet <= cal_quiet + 16'd1;
                end else begin
                    cal_quiet <= 16'd0;
                end
            end
        end
    end
    function signed [32:0] trunc_shift;
        input signed [32:0] v;
        input [4:0] sh;
        begin
            if (sh == 0) trunc_shift = v;
            else if (v >= 0) trunc_shift = v >>> sh;
            else trunc_shift = -((-v) >>> sh);
        end
    endfunction
endmodule
