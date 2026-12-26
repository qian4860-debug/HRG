// B1: Q16.8 redundant signed-weight recombination with Q16.16 guarded W1.
// Multiplier-free: W1*s1 is a 4-term shift-add on |s1|, followed by a
// balanced 5-level adder tree over the 14 signed SAR terms, LUT and offset.
module adc_dec_weight_recomb #(
    parameter CHIP_ID = 0
) (
    input  wire signed [4:0]  s1,
    input  wire [13:0]        sar_bits,
    input  wire signed [31:0] w1_q16,
    input  wire signed [31:0] offset_q8,
    input  wire               cal_lut_en,
    input  wire [191:0]       lut_flat,
    output reg  signed [31:0] raw_q
);
    localparam integer M = (CHIP_ID == 1) ? 14 : 12;
    integer j;
    integer si;
    integer li;
    reg signed [31:0] w1_ext, s1mag, wabs;
    reg signed [31:0] p0, p1, p2, p3, p4, wsum;
    reg signed [31:0] w1_term;
    reg signed [31:0] wtmp, ltmp;
    reg signed [31:0] t [0:16];
    reg signed [31:0] a0, a1, a2, a3, a4, a5, a6, a7, a8;
    reg signed [31:0] b0, b1, b2, b3, c0, c1, d0;
    always @* begin
        w1_ext = w1_q16;
        // |s1| <= 15 -> at most four conditional shift terms.
        if (s1[4]) s1mag = -{{27{s1[4]}}, s1};
        else       s1mag =  {{27{s1[4]}}, s1};
        p0 = s1mag[0] ? w1_ext : 32'sd0;
        p1 = s1mag[1] ? (w1_ext <<< 1) : 32'sd0;
        p2 = s1mag[2] ? (w1_ext <<< 2) : 32'sd0;
        p3 = s1mag[3] ? (w1_ext <<< 3) : 32'sd0;
        p4 = 32'sd0;
        wsum = (p0 + p1) + (p2 + p3) + p4;
        if (s1[4]) wabs = -wsum; else wabs = wsum;
        w1_term = (wabs + 32'sd128) >>> 8;   // Q16.16*int -> Q16.8, rounded

        t[0] = w1_term;
        for (j = 0; j < 14; j = j + 1) begin
            if (j < M) begin
                wtmp = wsar_half_q8(j, CHIP_ID);
                if (sar_bits[M-1-j]) t[j+1] = wtmp;
                else                  t[j+1] = -wtmp;
            end else begin
                t[j+1] = 32'sd0;
            end
        end
        t[15] = offset_q8;
        t[16] = 32'sd0;
        if (cal_lut_en) begin
            si = s1;
            if (CHIP_ID == 0) li = si + 8;
            else li = (si + 15) / 2;
            if (li < 0) li = 0;
            if (li > 15) li = 15;
            ltmp = {{20{lut_flat[li*12+11]}}, lut_flat[li*12 +: 12]};
            t[16] = ltmp;
        end
        a0 = t[0] + t[1];   a1 = t[2] + t[3];
        a2 = t[4] + t[5];   a3 = t[6] + t[7];
        a4 = t[8] + t[9];   a5 = t[10] + t[11];
        a6 = t[12] + t[13]; a7 = t[14] + t[15];
        a8 = t[16];
        b0 = a0 + a1; b1 = a2 + a3; b2 = a4 + a5; b3 = a6 + a7;
        c0 = b0 + b1; c1 = b2 + b3;
        d0 = c0 + c1;
        raw_q = d0 + a8;
    end
    // Half-scaled output code weights in Q16.8: weight/2 * 256 = weight*128.
    function signed [31:0] wsar_half_q8;
        input integer idx;
        input integer cid;
        reg signed [23:0] wv;
        begin
            wv = 24'sd0;
            if (cid == 0) begin
                case (idx)
                    0: wv=24'sd131072;  1: wv=24'sd65536;
                    2: wv=24'sd32768;   3: wv=24'sd16384;
                    4: wv=24'sd8192;    5: wv=24'sd8192;
                    6: wv=24'sd4096;    7: wv=24'sd2048;
                    8: wv=24'sd1024;    9: wv=24'sd512;
                    10: wv=24'sd256;   11: wv=24'sd128;
                    default: wv=24'sd0;
                endcase
            end else begin
                case (idx)
                    0: wv=24'sd524288;  1: wv=24'sd262144;
                    2: wv=24'sd131072;  3: wv=24'sd65536;
                    4: wv=24'sd32768;   5: wv=24'sd16384;
                    6: wv=24'sd16384;   7: wv=24'sd8192;
                    8: wv=24'sd4096;    9: wv=24'sd2048;
                    10: wv=24'sd1024;  11: wv=24'sd512;
                    12: wv=24'sd256;   13: wv=24'sd128;
                    default: wv=24'sd0;
                endcase
            end
            wsar_half_q8 = {{8{wv[23]}}, wv};
        end
    endfunction
endmodule
