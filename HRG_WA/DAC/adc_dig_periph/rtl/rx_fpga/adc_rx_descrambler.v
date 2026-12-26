// Downstream inverse of B5: undo RAND first, then undo ABP.
module adc_rx_descrambler #(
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
    reg [N_OUT-1:0] z;
    always @* begin
        z = data_in;
        if (rand_en && z[0])
            z = z ^ RANDMASK;
        if (abp_en)
            z = z ^ ODDMASK;
        data_out = z;
        of_out = of_in;
    end
endmodule
