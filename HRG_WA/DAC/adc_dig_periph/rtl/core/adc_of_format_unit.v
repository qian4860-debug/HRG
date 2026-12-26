// B4: RNE, saturate/clamp with OF, two's/offset binary and optional Gray.
module adc_of_format_unit #(
    parameter N_OUT = 16
) (
    input  wire                     clk,
    input  wire                     rst_n,
    input  wire                     clear,
    input  wire                     in_valid,
    input  wire signed [31:0]       sub_q,
    input  wire                     cfg_twoscomp,
    input  wire                     cfg_gray_en,
    input  wire                     cfg_of_mask,
    output reg                      out_valid,
    output reg  [N_OUT-1:0]         data_out,
    output reg                      of_out
);
    localparam signed [32:0] MAXV = (33'sd1 <<< (N_OUT-1)) - 33'sd1;
    localparam signed [32:0] MINV = -(33'sd1 <<< (N_OUT-1));
    reg signed [32:0] qint;
    reg signed [32:0] qsum;
    reg signed [32:0] rnd;
    reg signed [32:0] satv;
    reg [N_OUT-1:0] tc;
    reg [N_OUT-1:0] xfmt;
    reg [N_OUT-1:0] grayv;
    always @(posedge clk) begin
        if (!rst_n) begin
            out_valid <= 1'b0;
            data_out <= {N_OUT{1'b0}};
            of_out <= 1'b0;
        end else if (clear) begin
            out_valid <= 1'b0;
            of_out <= 1'b0;
        end else begin
            out_valid <= in_valid;
            if (in_valid) begin
                qint = {sub_q[31], sub_q} >>> 8;
                qsum = {sub_q[31], sub_q} + 33'sd127 + {32'd0, qint[0]};
                rnd = qsum >>> 8;               // round-to-nearest-even
                if (rnd > MAXV) begin
                    satv = MAXV;
                    of_out <= ~cfg_of_mask;
                end else if (rnd < MINV) begin
                    satv = MINV;
                    of_out <= ~cfg_of_mask;
                end else begin
                    satv = rnd;
                    of_out <= 1'b0;
                end
                tc = satv[N_OUT-1:0];
                if (cfg_twoscomp)
                    xfmt = tc;
                else
                    xfmt = {~tc[N_OUT-1], tc[N_OUT-2:0]};
                if (cfg_gray_en)
                    grayv = xfmt ^ (xfmt >> 1);
                else
                    grayv = xfmt;
                data_out <= grayv;
            end
        end
    end
endmodule
