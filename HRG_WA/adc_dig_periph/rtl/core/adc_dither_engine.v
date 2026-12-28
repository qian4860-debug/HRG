// ============================================================================
// B2: 31-bit Galois LFSR (disjoint taps ua=[23:20], ub=[30:27], pn_g=[15])
//     + Uniform/TPDF + 15-element DWA + delay-aligned digital subtraction.
//     All analog Dither Cap-DAC control outputs exported to pipe_adc_dig_top!
// ============================================================================
module adc_dither_engine #(
    parameter integer DLY_DEPTH = 2
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clear,
    input  wire               in_valid,
    input  wire signed [25:0] raw_q,
    input  wire signed [31:0] alpha_q16,
    input  wire               dith_en,
    input  wire               dith_tpdf,
    input  wire               dith_dwa_en,
    input  wire               dith_pn_g_en,
    input  wire               dith_sub_en,
    input  wire [1:0]         dith_amp,
    output reg                out_valid,
    output reg  signed [25:0] sub_q,
    output reg  signed [6:0]  d_new,
    output reg  signed [6:0]  d_use_out,
    output reg  signed [1:0]  pn_g_new,
    output reg  signed [1:0]  pn_g_use_out,
    output reg  [3:0]         dwa_code,
    output reg  [14:0]        dwa_therm
);
    reg [30:0] lfsr31;
    reg signed [6:0] dly [0:DLY_DEPTH-1];
    reg signed [1:0] pn_dly [0:DLY_DEPTH-1];
    reg [3:0] dwa_ptr;

    function [30:0] lfsr_advance8;
        input [30:0] s;
        integer k;
        reg [30:0] t;
        begin
            t = s;
            for (k = 0; k < 8; k = k + 1) begin
                if (t[0]) t = (t >> 1) ^ 31'h4800_0000;
                else      t = (t >> 1);
            end
            lfsr_advance8 = t;
        end
    endfunction

    // Disjoint LFSR taps (zero bit overlap!)
    wire [3:0] ua = lfsr31[23:20];
    wire [3:0] ub = lfsr31[30:27];
    wire       pn_bit = lfsr31[15];

    wire signed [7:0] dua = ($signed({1'b0, ua}) <<< 1) - 8'sd15;
    wire signed [7:0] dub = ($signed({1'b0, ub}) <<< 1) - 8'sd15;
    wire signed [7:0] du  = dith_tpdf ? (dua + dub) : dua;
    wire signed [7:0] d_trunc = du[7] ? -((-du) >>> dith_amp) : (du >>> dith_amp);
    wire signed [6:0] d_scaled = dith_en ? d_trunc[6:0] : 7'sd0;
    wire signed [1:0] pn_scaled = dith_pn_g_en ? (pn_bit ? 2'sd1 : -2'sd1) : 2'sd0;

    wire signed [6:0] d_use_w = dly[DLY_DEPTH-1];
    wire signed [1:0] pn_use_w = pn_dly[DLY_DEPTH-1];

    // Multiplier-free 5-term shift-add for |d_use| <= 30
    wire [5:0] dmag = d_use_w[6] ? (~d_use_w[5:0] + 6'd1) : d_use_w[5:0];
    wire signed [37:0] alpha_ext = {{6{alpha_q16[31]}}, alpha_q16};
    wire signed [37:0] ap0 = dmag[0] ?  alpha_ext        : 38'sd0;
    wire signed [37:0] ap1 = dmag[1] ? (alpha_ext <<< 1) : 38'sd0;
    wire signed [37:0] ap2 = dmag[2] ? (alpha_ext <<< 2) : 38'sd0;
    wire signed [37:0] ap3 = dmag[3] ? (alpha_ext <<< 3) : 38'sd0;
    wire signed [37:0] ap4 = dmag[4] ? (alpha_ext <<< 4) : 38'sd0;
    wire signed [37:0] amag = (ap0 + ap1) + (ap2 + ap3) + ap4;
    wire signed [37:0] aprod = d_use_w[6] ? -amag : amag;
    wire signed [37:0] sub_shift = aprod >>> 10;
    wire signed [25:0] sub_term = sub_shift[25:0];
    wire signed [25:0] sub_calc = (dith_en && dith_sub_en) ? (raw_q - sub_term) : raw_q;

    // 15-element DWA thermometer rotation
    wire signed [7:0] addv = {d_scaled[6], d_scaled} + 8'sd32;
    wire [3:0] code_calc = addv[7] ? 4'd0 : (addv[6] ? 4'd15 : addv[5:2]);
    wire [14:0] base15 = (15'h0001 << code_calc) - 15'h0001;
    wire [29:0] rot_dbl = {base15, base15} << dwa_ptr;
    wire [14:0] rot15 = rot_dbl[29:15];
    wire [4:0] ptr_sum = {1'b0, dwa_ptr} + {1'b0, code_calc};
    wire [3:0] ptr_next = (ptr_sum >= 5'd30) ? (ptr_sum - 5'd30) :
                          (ptr_sum >= 5'd15) ? (ptr_sum - 5'd15) : ptr_sum[3:0];

    wire active_lfsr = dith_en | dith_pn_g_en;
    wire [30:0] lfsr_next = lfsr_advance8(lfsr31);

    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr31       <= 31'h5A3C_96E1;
            out_valid    <= 1'b0;
            sub_q        <= 26'sd0;
            d_new        <= 7'sd0;
            d_use_out    <= 7'sd0;
            pn_g_new     <= 2'sd0;
            pn_g_use_out <= 2'sd0;
            dwa_code     <= 4'd0;
            dwa_therm    <= 15'd0;
            dwa_ptr      <= 4'd0;
            for (i = 0; i < DLY_DEPTH; i = i + 1) begin
                dly[i]    <= 7'sd0;
                pn_dly[i] <= 2'sd0;
            end
        end else if (clear) begin
            out_valid    <= 1'b0;
            sub_q        <= 26'sd0;
            d_new        <= 7'sd0;
            d_use_out    <= 7'sd0;
            pn_g_new     <= 2'sd0;
            pn_g_use_out <= 2'sd0;
            dwa_code     <= 4'd0;
            dwa_therm    <= 15'd0;
            for (i = 0; i < DLY_DEPTH; i = i + 1) begin
                dly[i]    <= 7'sd0;
                pn_dly[i] <= 2'sd0;
            end
        end else if (in_valid) begin
            out_valid <= 1'b1;
            if (active_lfsr) begin
                lfsr31       <= lfsr_next;
                d_new        <= d_scaled;
                pn_g_new     <= pn_scaled;
                dly[0]       <= d_scaled;
                pn_dly[0]    <= pn_scaled;
                for (i = 1; i < DLY_DEPTH; i = i + 1) begin
                    dly[i]    <= dly[i-1];
                    pn_dly[i] <= pn_dly[i-1];
                end
                d_use_out    <= d_use_w;
                pn_g_use_out <= pn_use_w;
                sub_q        <= sub_calc;
                if (dith_en) begin
                    dwa_code <= code_calc;
                    if (dith_dwa_en) begin
                        dwa_therm <= rot15;
                        dwa_ptr   <= ptr_next;
                    end else begin
                        dwa_therm <= 15'd0;
                    end
                end else begin
                    dwa_code  <= 4'd0;
                    dwa_therm <= 15'd0;
                end
            end else begin
                d_new        <= 7'sd0;
                d_use_out    <= 7'sd0;
                pn_g_new     <= 2'sd0;
                pn_g_use_out <= 2'sd0;
                sub_q        <= raw_q;
                dwa_code     <= 4'd0;
                dwa_therm    <= 15'd0;
                for (i = 0; i < DLY_DEPTH; i = i + 1) begin
                    dly[i]    <= 7'sd0;
                    pn_dly[i] <= 2'sd0;
                end
            end
        end else begin
            out_valid <= 1'b0;
        end
    end
endmodule
