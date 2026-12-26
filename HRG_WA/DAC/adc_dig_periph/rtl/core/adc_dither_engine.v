// B2: 31-bit Galois LFSR, whitened TPDF/Uniform draws, DWA view, delay+sub.
module adc_dither_engine #(
    parameter DLY_DEPTH = 2
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clear,
    input  wire               in_valid,
    input  wire signed [31:0] raw_q,
    input  wire signed [31:0] alpha_q16,
    input  wire               dith_en,
    input  wire               dith_tpdf,
    input  wire               dith_dwa_en,
    input  wire               dith_sub_en,
    input  wire [1:0]         dith_amp,
    output reg                out_valid,
    output reg  signed [31:0] sub_q,
    output reg  signed [6:0]  d_new,
    output reg  signed [6:0]  d_use_out,
    output reg  [3:0]         dwa_code,
    output reg  [14:0]        dwa_therm
);
    reg [30:0] lfsr31;
    reg [30:0] lfsr_next;
    reg signed [6:0] dly [0:DLY_DEPTH-1];
    reg [3:0] dwa_ptr;
    reg [3:0] ua;
    reg [3:0] ub;
    reg signed [7:0] dua;
    reg signed [7:0] dub;
    reg signed [7:0] du;
    reg signed [7:0] dtmp;
    reg signed [6:0] dscaled;
    reg signed [6:0] duse;
    reg signed [39:0] aprod;
    reg signed [39:0] alpha_ext;
    reg [5:0] dmag;
    reg signed [39:0] ap0, ap1, ap2, ap3, ap4, amag;
    reg signed [31:0] substerm;
    reg signed [31:0] subcalc;
    reg [7:0] addv;
    reg [3:0] codecalc;
    reg [14:0] base15;
    reg [29:0] wshift;
    reg [14:0] rot15;
    reg [7:0] ptrsum;
    integer i;
    always @* begin
        lfsr_next = lfsr_advance8(lfsr31);
        ua = lfsr31[27:24];
        ub = lfsr31[30:27];
        dua = $signed({1'b0, ua}) * 2 - 15;
        dub = $signed({1'b0, ub}) * 2 - 15;
        du = dith_tpdf ? (dua + dub) : dua;
        if (du < 0)
            dtmp = -((-du) >>> dith_amp);
        else
            dtmp = du >>> dith_amp;
        dscaled = dtmp[6:0];
        duse = dly[DLY_DEPTH-1];
        alpha_ext = {{8{alpha_q16[31]}}, alpha_q16};
        // |d_use| <= 30: replace a signed multiplier by four shift-add terms.
        if (duse[6]) dmag = -duse;
        else         dmag = duse;
        ap0 = dmag[0] ? alpha_ext : 40'sd0;
        ap1 = dmag[1] ? (alpha_ext <<< 1) : 40'sd0;
        ap2 = dmag[2] ? (alpha_ext <<< 2) : 40'sd0;
        ap3 = dmag[3] ? (alpha_ext <<< 3) : 40'sd0;
        ap4 = dmag[4] ? (alpha_ext <<< 4) : 40'sd0;
        amag = (ap0 + ap1) + (ap2 + ap3) + ap4;
        if (duse[6]) aprod = -amag; else aprod = amag;
        substerm = aprod >>> 10;               // quarter-LSB dither code to Q8
        subcalc = raw_q;
        if (dith_en && dith_sub_en)
            subcalc = raw_q - substerm;
        addv = dscaled + 8'sd32;
        codecalc = addv[7:2];
        base15 = (15'h0001 << codecalc) - 15'h0001;
        ptrsum = {4'd0, dwa_ptr} + {4'd0, codecalc};
        if (ptrsum >= 8'd30) ptrsum = ptrsum - 8'd30;
        else if (ptrsum >= 8'd15) ptrsum = ptrsum - 8'd15;
        if (dwa_ptr == 4'd0)
            rot15 = base15;
        else begin
            wshift = {15'd0, base15} << dwa_ptr;
            rot15 = wshift[14:0] | (base15 >> (15 - dwa_ptr));
        end
    end
    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr31 <= 31'h5A3C96E1;
            out_valid <= 1'b0;
            sub_q <= 32'sd0;
            d_new <= 7'sd0;
            d_use_out <= 7'sd0;
            dwa_code <= 4'd0;
            dwa_therm <= 15'd0;
            dwa_ptr <= 4'd0;
            for (i = 0; i < DLY_DEPTH; i = i + 1)
                dly[i] <= 7'sd0;
        end else if (clear) begin
            out_valid <= 1'b0;
            sub_q <= 32'sd0;
            d_new <= 7'sd0;
            d_use_out <= 7'sd0;
            dwa_therm <= 15'd0;
            for (i = 0; i < DLY_DEPTH; i = i + 1)
                dly[i] <= 7'sd0;
        end else if (in_valid) begin
            out_valid <= 1'b1;
            if (dith_en) begin
                lfsr31 <= lfsr_next;
                d_new <= dscaled;
                dly[0] <= dscaled;
                for (i = 1; i < DLY_DEPTH; i = i + 1)
                    dly[i] <= dly[i-1];
                d_use_out <= duse;
                sub_q <= subcalc;
                dwa_code <= codecalc;
                if (dith_dwa_en) begin
                    dwa_therm <= rot15;
                    dwa_ptr <= ptrsum[3:0];
                end else begin
                    dwa_therm <= 15'd0;
                end
            end else begin
                d_new <= 7'sd0;
                d_use_out <= 7'sd0;
                sub_q <= raw_q;
                dwa_code <= 4'd0;
                dwa_therm <= 15'd0;
                for (i = 0; i < DLY_DEPTH; i = i + 1)
                    dly[i] <= 7'sd0;
            end
        end else begin
            out_valid <= 1'b0;
        end
    end
    function [30:0] lfsr_advance8;
        input [30:0] s;
        integer k;
        reg [30:0] t;
        begin
            t = s;
            for (k = 0; k < 8; k = k + 1) begin
                if (t[0]) t = (t >> 1) ^ 31'h48000000;
                else      t = t >> 1;
            end
            lfsr_advance8 = t;
        end
    endfunction
endmodule
