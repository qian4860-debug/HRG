// B5: combinational ABP and LTC2217-style RAND (D[N-1:1] ^= D0).
module adc_emi_scrambler #(
    parameter N_OUT = 16
) (
    input  wire [N_OUT-1:0] data_in,
    input  wire             of_in,
    input  wire             abp_en,
    input  wire             rand_en,
    output reg  [N_OUT-1:0] data_out,
    output reg              of_out
);
    localparam [N_OUT-1:0] ALLONES = {N_OUT{1'b1}};
    localparam [N_OUT-1:0] ODDMASK = (N_OUT == 16) ? 16'hAAAA : 16'h2AAA;
    localparam [N_OUT-1:0] RANDMASK = ALLONES ^ {{(N_OUT-1){1'b0}}, 1'b1};
    reg [N_OUT-1:0] y;
    always @* begin
        y = abp_en ? (data_in ^ ODDMASK) : data_in;
        if (rand_en && y[0])
            data_out = y ^ RANDMASK;
        else
            data_out = y;
        of_out = of_in;
    end
endmodule
