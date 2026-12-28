// ============================================================================
// B1: REGISTERED Q18.8 multiplier-free CSA redundant weight recombination
//     + SPI-programmable W_SAR_TRIM[0..13], D_OS, and live 16-entry LUT_S1.
//     Pipeline registration breaks the B1->B2 path to close 125 MHz @ DBH 180nm!
// ============================================================================
module adc_dec_weight_recomb #(
    parameter CHIP_ID = 0
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clear,
    input  wire               in_valid,
    input  wire signed [4:0]  s1,
    input  wire [13:0]        sar_bits,
    input  wire signed [31:0] w1_q16,
    input  wire signed [15:0] d_os_q4,
    input  wire [111:0]       w_sar_trim_flat, // 14 x 8-bit signed Q4.4
    input  wire               cal_lut_en,
    input  wire [191:0]       lut_flat,        // 16 x 12-bit signed Q4.8
    output reg                out_valid,
    output reg  signed [25:0] raw_q,
    output reg  signed [4:0]  s1_out
);
    localparam integer M = (CHIP_ID == 1) ? 14 : 12;

    // Multiplier-free shift-add for |s1| <= 15 on w1_q16 (Q16.16 -> Q18.8)
    wire [4:0] s1_mag = s1[4] ? (~s1 + 5'd1) : s1;
    wire signed [35:0] w1_ext = {{4{w1_q16[31]}}, w1_q16};
    wire signed [35:0] p0 = s1_mag[0] ?  w1_ext        : 36'sd0;
    wire signed [35:0] p1 = s1_mag[1] ? (w1_ext <<< 1) : 36'sd0;
    wire signed [35:0] p2 = s1_mag[2] ? (w1_ext <<< 2) : 36'sd0;
    wire signed [35:0] p3 = s1_mag[3] ? (w1_ext <<< 3) : 36'sd0;
    wire signed [35:0] wsum = (p0 + p1) + (p2 + p3);
    wire signed [35:0] wabs = s1[4] ? -wsum : wsum;
    wire signed [35:0] w1_rnd = (wabs + 36'sd128) >>> 8;
    wire signed [25:0] w1_term = w1_rnd[25:0];

    // Nominal SAR weights in Q18.8 (2255: full 14b scale; 2217: /2 for 16b range)
    function signed [25:0] wsar_nom_q8;
        input integer idx;
        begin
            if (CHIP_ID == 0) begin
                case (idx)
                    0:  wsar_nom_q8 = 26'sd262144; // 1024 * 256
                    1:  wsar_nom_q8 = 26'sd131072;
                    2:  wsar_nom_q8 = 26'sd65536;
                    3:  wsar_nom_q8 = 26'sd32768;
                    4:  wsar_nom_q8 = 26'sd16384;
                    5:  wsar_nom_q8 = 26'sd16384;  // redundant 64
                    6:  wsar_nom_q8 = 26'sd8192;
                    7:  wsar_nom_q8 = 26'sd4096;
                    8:  wsar_nom_q8 = 26'sd2048;
                    9:  wsar_nom_q8 = 26'sd1024;
                    10: wsar_nom_q8 = 26'sd512;
                    11: wsar_nom_q8 = 26'sd256;
                    default: wsar_nom_q8 = 26'sd0;
                endcase
            end else begin
                case (idx)
                    0:  wsar_nom_q8 = 26'sd524288; // 4096/2 * 256
                    1:  wsar_nom_q8 = 26'sd262144;
                    2:  wsar_nom_q8 = 26'sd131072;
                    3:  wsar_nom_q8 = 26'sd65536;
                    4:  wsar_nom_q8 = 26'sd32768;
                    5:  wsar_nom_q8 = 26'sd16384;
                    6:  wsar_nom_q8 = 26'sd16384;  // redundant 128/2
                    7:  wsar_nom_q8 = 26'sd8192;
                    8:  wsar_nom_q8 = 26'sd4096;
                    9:  wsar_nom_q8 = 26'sd2048;
                    10: wsar_nom_q8 = 26'sd1024;
                    11: wsar_nom_q8 = 26'sd512;
                    12: wsar_nom_q8 = 26'sd256;
                    13: wsar_nom_q8 = 26'sd128;
                    default: wsar_nom_q8 = 26'sd0;
                endcase
            end
        end
    endfunction

    // Stage-1 16-entry LUT index (zero division hardware!)
    wire signed [5:0] s1_ext6 = {s1[4], s1};
    wire signed [5:0] lut_raw_idx = (CHIP_ID == 0) ? (s1_ext6 + 6'sd8)
                                                   : ((s1_ext6 + 6'sd15) >>> 1);
    wire [3:0] lut_idx = (lut_raw_idx < 6'sd0)  ? 4'd0  :
                         (lut_raw_idx > 6'sd15) ? 4'd15 : lut_raw_idx[3:0];

    reg signed [11:0] lut_sel;
    always @* begin
        case (lut_idx)
            4'd0:  lut_sel = lut_flat[11:0];
            4'd1:  lut_sel = lut_flat[23:12];
            4'd2:  lut_sel = lut_flat[35:24];
            4'd3:  lut_sel = lut_flat[47:36];
            4'd4:  lut_sel = lut_flat[59:48];
            4'd5:  lut_sel = lut_flat[71:60];
            4'd6:  lut_sel = lut_flat[83:72];
            4'd7:  lut_sel = lut_flat[95:84];
            4'd8:  lut_sel = lut_flat[107:96];
            4'd9:  lut_sel = lut_flat[119:108];
            4'd10: lut_sel = lut_flat[131:120];
            4'd11: lut_sel = lut_flat[143:132];
            4'd12: lut_sel = lut_flat[155:144];
            4'd13: lut_sel = lut_flat[167:156];
            4'd14: lut_sel = lut_flat[179:168];
            default: lut_sel = lut_flat[191:180];
        endcase
    end

    wire signed [25:0] lut_term = cal_lut_en ? {{14{lut_sel[11]}}, lut_sel} : 26'sd0;
    wire signed [25:0] os_term  = {{6{d_os_q4[15]}}, d_os_q4, 4'b0000};

    // 14 signed trimmed SAR bit terms
    wire signed [25:0] sterm [0:13];
    genvar j;
    generate
        for (j = 0; j < 14; j = j + 1) begin : g_sar_terms
            if (j < M) begin : g_active
                wire signed [7:0] trim8 = w_sar_trim_flat[j*8 +: 8];
                wire signed [25:0] trim_q8 = {{14{trim8[7]}}, trim8, 4'b0000};
                wire signed [25:0] w_eff = wsar_nom_q8(j) + trim_q8;
                assign sterm[j] = sar_bits[M-1-j] ? w_eff : -w_eff;
            end else begin : g_zero
                assign sterm[j] = 26'sd0;
            end
        end
    endgenerate

    // Balanced 4-level binary adder tree (16 inputs: 14 SAR + os + lut, then + w1)
    // Hierarchical 4-input sub-blocks keep CSA depth minimal and enable fast
    // formal equivalence closure across DC/Formality versions without autoungroup.
    wire signed [25:0] b0, b1, b2, b3;
    adc_b1_sum4 u_sum4_0 (.i0(sterm[0]),  .i1(sterm[1]),  .i2(sterm[2]),  .i3(sterm[3]),  .y(b0));
    adc_b1_sum4 u_sum4_1 (.i0(sterm[4]),  .i1(sterm[5]),  .i2(sterm[6]),  .i3(sterm[7]),  .y(b1));
    adc_b1_sum4 u_sum4_2 (.i0(sterm[8]),  .i1(sterm[9]),  .i2(sterm[10]), .i3(sterm[11]), .y(b2));
    adc_b1_sum4 u_sum4_3 (.i0(sterm[12]), .i1(sterm[13]), .i2(os_term),   .i3(lut_term),  .y(b3));

    wire signed [25:0] sar_os_lut_sum;
    adc_b1_sum4 u_sum4_top (.i0(b0), .i1(b1), .i2(b2), .i3(b3), .y(sar_os_lut_sum));
    wire signed [25:0] raw_next = w1_term + sar_os_lut_sum;

    always @(posedge clk) begin
        if (!rst_n) begin
            out_valid <= 1'b0;
            raw_q     <= 26'sd0;
            s1_out    <= 5'sd0;
        end else if (clear) begin
            out_valid <= 1'b0;
            raw_q     <= 26'sd0;
            s1_out    <= 5'sd0;
        end else begin
            out_valid <= in_valid;
            if (in_valid) begin
                raw_q  <= raw_next;
                s1_out <= s1;
            end
        end
    end
endmodule

module adc_b1_sum4 (
    input  wire signed [25:0] i0,
    input  wire signed [25:0] i1,
    input  wire signed [25:0] i2,
    input  wire signed [25:0] i3,
    output wire signed [25:0] y
);
    wire signed [25:0] s0 = i0 + i1;
    wire signed [25:0] s1 = i2 + i3;
    assign y = s0 + s1;
endmodule
