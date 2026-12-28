// ============================================================================
// B5: Combinational ABP (odd-bit invert) + LTC2217 Fig.13 RAND (D[N-1:1]^D0)
//     OF and CLKOUT are untouched per LTC2217/LTC2185 datasheets.
// ============================================================================
module adc_emi_scrambler #(
    parameter integer N_OUT = 16
) (
    input  wire [N_OUT-1:0] data_in,
    input  wire             of_in,
    input  wire             abp_en,
    input  wire             rand_en,
    output wire [N_OUT-1:0] data_out,
    output wire             of_out
);
    localparam [N_OUT-1:0] ODD_MASK  = (N_OUT == 16) ? 16'hAAAA : 14'h2AAA;
    localparam [N_OUT-1:0] RAND_MASK = (N_OUT == 16) ? 16'hFFFE : 14'h3FFE;

    wire [N_OUT-1:0] y = abp_en ? (data_in ^ ODD_MASK) : data_in;
    assign data_out = (rand_en && y[0]) ? (y ^ RAND_MASK) : y;
    assign of_out   = of_in;
endmodule
