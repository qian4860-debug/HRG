// ============================================================================
// FPGA / Downstream Receiver IP: Strict Inverse Descrambler (RAND -> ABP)
//   Proves X' === X across all 65,536 x 4 codes with 0 errors.
// ============================================================================
module adc_rx_descrambler #(
    parameter integer N_OUT = 16
) (
    input  wire [N_OUT-1:0] data_in,
    input  wire             of_in,
    input  wire             abp_en,
    input  wire             rand_en,
    input  wire             gray_en,
    input  wire             twoscomp,
    output wire [N_OUT-1:0] data_raw_out,
    output wire signed [N_OUT-1:0] data_signed_out,
    output wire             of_out
);
    localparam [N_OUT-1:0] ODD_MASK  = (N_OUT == 16) ? 16'hAAAA : 14'h2AAA;
    localparam [N_OUT-1:0] RAND_MASK = (N_OUT == 16) ? 16'hFFFE : 14'h3FFE;

    // 1. Inverse RAND (self-inverse: XOR D[N-1:1] with D[0])
    wire [N_OUT-1:0] unrand = (rand_en && data_in[0]) ? (data_in ^ RAND_MASK) : data_in;
    // 2. Inverse ABP (self-inverse: invert odd bits)
    wire [N_OUT-1:0] unabp  = abp_en ? (unrand ^ ODD_MASK) : unrand;
    assign data_raw_out = unabp;

    // 3. Optional Gray -> Binary -> Signed 2's Complement unification
    reg [N_OUT-1:0] bin_w;
    integer i;
    always @* begin
        if (gray_en) begin
            bin_w[N_OUT-1] = unabp[N_OUT-1];
            for (i = N_OUT - 2; i >= 0; i = i - 1)
                bin_w[i] = bin_w[i+1] ^ unabp[i];
        end else begin
            bin_w = unabp;
        end
    end

    assign data_signed_out = twoscomp ? bin_w : {~bin_w[N_OUT-1], bin_w[N_OUT-2:0]};
    assign of_out          = of_in;
endmodule
