// ============================================================================
// B4: Combinational RNE rounding, no-wrap OF saturation, Offset/2's/Gray.
//     Paired with B5 -> B6 register stage (1 balanced pipeline cycle, ~2.5 ns).
// ============================================================================
module adc_of_format_unit #(
    parameter integer N_OUT = 16
) (
    input  wire signed [25:0] sub_q,
    input  wire               cfg_twoscomp,
    input  wire               cfg_gray_en,
    input  wire               cfg_of_mask,
    output wire [N_OUT-1:0]   data_out,
    output wire               of_raw,
    output wire               of_out
);
    localparam signed [18:0] MAXV = (19'sd1 <<< (N_OUT - 1)) - 19'sd1;
    localparam signed [18:0] MINV = -(19'sd1 <<< (N_OUT - 1));

    wire signed [26:0] sub_ext = {sub_q[25], sub_q};
    wire               lsb_odd = sub_q[8];
    wire signed [26:0] qsum    = sub_ext + 27'sd127 + {26'd0, lsb_odd};
    wire signed [18:0] rnd     = qsum[26:8];

    wire ovf_hi = (rnd > MAXV);
    wire ovf_lo = (rnd < MINV);
    wire signed [18:0] satv = ovf_hi ? MAXV : (ovf_lo ? MINV : rnd);

    assign of_raw = ovf_hi | ovf_lo;
    assign of_out = of_raw & ~cfg_of_mask;

    wire [N_OUT-1:0] tc   = satv[N_OUT-1:0];
    wire [N_OUT-1:0] xfmt = cfg_twoscomp ? tc : {~tc[N_OUT-1], tc[N_OUT-2:0]};
    assign data_out = cfg_gray_en ? (xfmt ^ {1'b0, xfmt[N_OUT-1:1]}) : xfmt;
endmodule
