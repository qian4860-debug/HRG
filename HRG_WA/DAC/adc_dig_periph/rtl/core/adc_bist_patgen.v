// B6: programmable BIST patterns including parallel ITU-T O.150 PN9/PN23.
module adc_bist_patgen #(
    parameter N_OUT = 16
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clear,
    input  wire               restart,
    input  wire               in_valid,
    input  wire [N_OUT-1:0]   data_in,
    input  wire               of_in,
    input  wire [2:0]         outtest,
    input  wire [15:0]        user_pat,
    output reg                out_valid,
    output reg  [N_OUT-1:0]   data_out,
    output reg                of_out
);
    localparam [N_OUT-1:0] ALLONES = {N_OUT{1'b1}};
    reg [8:0] lfsr9;
    reg [22:0] lfsr23;
    reg chk;
    reg [15:0] ramp;
    wire [N_OUT+8:0] p9full;
    wire [N_OUT+22:0] p23full;
    assign p9full = pn9_word(lfsr9);
    assign p23full = pn23_word(lfsr23);
    wire [N_OUT-1:0] p9w = p9full[N_OUT-1:0];
    wire [N_OUT-1:0] p23w = p23full[N_OUT-1:0];
    wire [8:0] n9 = p9full[N_OUT+8:N_OUT];
    wire [22:0] n23 = p23full[N_OUT+22:N_OUT];
    reg [N_OUT-1:0] pat;
    always @* begin
        case (outtest)
            3'd0: pat = data_in;
            3'd1: pat = {N_OUT{1'b0}};
            3'd2: pat = ALLONES;
            3'd3: pat = chk ? 16'h5555 : 16'hAAAA;
            3'd4: pat = ramp[N_OUT-1:0];
            3'd5: pat = p9w;
            3'd6: pat = p23w;
            3'd7: pat = user_pat[N_OUT-1:0];
            default: pat = data_in;
        endcase
    end
    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr9 <= 9'h092;
            lfsr23 <= 23'h003AFF;
            chk <= 1'b0;
            ramp <= 16'd0;
            out_valid <= 1'b0;
            data_out <= {N_OUT{1'b0}};
            of_out <= 1'b0;
        end else if (clear) begin
            lfsr9 <= 9'h092;
            lfsr23 <= 23'h003AFF;
            chk <= 1'b0;
            ramp <= 16'd0;
            out_valid <= 1'b0;
            of_out <= 1'b0;
        end else if (restart) begin
            lfsr9 <= 9'h092;
            lfsr23 <= 23'h003AFF;
            chk <= 1'b0;
            ramp <= 16'd0;
            out_valid <= 1'b0;
        end else begin
            out_valid <= in_valid;
            if (in_valid) begin
                data_out <= pat;
                of_out <= (outtest == 3'd0) ? of_in : 1'b0;
                case (outtest)
                    3'd3: chk <= ~chk;
                    3'd4: ramp <= ramp + 16'd1;
                    3'd5: lfsr9 <= n9;
                    3'd6: lfsr23 <= n23;
                    default: begin end
                endcase
            end
        end
    end
    function [N_OUT+8:0] pn9_word;
        input [8:0] st;
        integer i;
        reg [8:0] s;
        reg [N_OUT-1:0] w;
        reg bitout;
        reg fb;
        begin
            s = st;
            w = {N_OUT{1'b0}};
            for (i = 0; i < N_OUT; i = i + 1) begin
                bitout = s[8];
                w = {w[N_OUT-2:0], bitout};
                fb = s[8] ^ s[4];
                s = {s[7:0], fb};
            end
            pn9_word = {s, w};
        end
    endfunction
    function [N_OUT+22:0] pn23_word;
        input [22:0] st;
        integer i;
        reg [22:0] s;
        reg [N_OUT-1:0] w;
        reg bitout;
        reg fb;
        begin
            s = st;
            w = {N_OUT{1'b0}};
            for (i = 0; i < N_OUT; i = i + 1) begin
                bitout = s[22];
                w = {w[N_OUT-2:0], bitout};
                fb = s[22] ^ s[17];
                s = {s[21:0], fb};
            end
            pn23_word = {s, w};
        end
    endfunction
endmodule
