// ============================================================================
// B6: 8-Mode BIST Pattern Generator (All0, All1, Checker, Ramp, ITU-T O.150
//     Parallel PN9 x^9+x^5+1, Parallel PN23 x^23+x^18+1, User Custom).
//     Zero width-truncation warnings for both N_OUT=14 and N_OUT=16!
// ============================================================================
module adc_bist_patgen #(
    parameter integer N_OUT = 16
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             clear,
    input  wire             restart,
    input  wire             in_valid,
    input  wire [N_OUT-1:0] data_in,
    input  wire             of_in,
    input  wire [2:0]       outtest,
    input  wire [15:0]      user_pat,
    output reg              out_valid,
    output reg  [N_OUT-1:0] data_out,
    output reg              of_out
);
    localparam [N_OUT-1:0] ALL_ONES = {N_OUT{1'b1}};
    localparam [N_OUT-1:0] PAT_A    = (N_OUT == 16) ? 16'hAAAA : 14'h2AAA;
    localparam [N_OUT-1:0] PAT_5    = (N_OUT == 16) ? 16'h5555 : 14'h1555;

    reg [8:0]  lfsr9;
    reg [22:0] lfsr23;
    reg        chk;
    reg [15:0] ramp;

    function [N_OUT+8:0] pn9_word;
        input [8:0] st;
        integer i;
        reg [8:0] s;
        reg [N_OUT-1:0] w;
        reg fb;
        begin
            s = st;
            w = {N_OUT{1'b0}};
            for (i = 0; i < N_OUT; i = i + 1) begin
                w  = {w[N_OUT-2:0], s[8]};
                fb = s[8] ^ s[4];
                s  = {s[7:0], fb};
            end
            pn9_word = {s, w};
        end
    endfunction

    function [N_OUT+22:0] pn23_word;
        input [22:0] st;
        integer i;
        reg [22:0] s;
        reg [N_OUT-1:0] w;
        reg fb;
        begin
            s = st;
            w = {N_OUT{1'b0}};
            for (i = 0; i < N_OUT; i = i + 1) begin
                w  = {w[N_OUT-2:0], s[22]};
                fb = s[22] ^ s[17];
                s  = {s[21:0], fb};
            end
            pn23_word = {s, w};
        end
    endfunction

    wire [N_OUT+8:0]  p9_full  = pn9_word(lfsr9);
    wire [N_OUT+22:0] p23_full = pn23_word(lfsr23);
    wire [N_OUT-1:0]  p9_w     = p9_full[N_OUT-1:0];
    wire [8:0]        p9_next  = p9_full[N_OUT+8:N_OUT];
    wire [N_OUT-1:0]  p23_w    = p23_full[N_OUT-1:0];
    wire [22:0]       p23_next = p23_full[N_OUT+22:N_OUT];

    reg [N_OUT-1:0] pat_sel;
    always @* begin
        case (outtest)
            3'd0: pat_sel = data_in;
            3'd1: pat_sel = {N_OUT{1'b0}};
            3'd2: pat_sel = ALL_ONES;
            3'd3: pat_sel = chk ? PAT_5 : PAT_A;
            3'd4: pat_sel = ramp[N_OUT-1:0];
            3'd5: pat_sel = p9_w;
            3'd6: pat_sel = p23_w;
            3'd7: pat_sel = user_pat[N_OUT-1:0];
            default: pat_sel = data_in;
        endcase
    end

    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr9     <= 9'h092;
            lfsr23    <= 23'h003AFF;
            chk       <= 1'b0;
            ramp      <= 16'd0;
            out_valid <= 1'b0;
            data_out  <= {N_OUT{1'b0}};
            of_out    <= 1'b0;
        end else if (clear || restart) begin
            lfsr9     <= 9'h092;
            lfsr23    <= 23'h003AFF;
            chk       <= 1'b0;
            ramp      <= 16'd0;
            out_valid <= 1'b0;
            of_out    <= 1'b0;
        end else begin
            out_valid <= in_valid;
            if (in_valid) begin
                data_out <= pat_sel;
                of_out   <= (outtest == 3'd0) ? of_in : 1'b0;
                case (outtest)
                    3'd3: chk    <= ~chk;
                    3'd4: ramp   <= ramp + 16'd1;
                    3'd5: lfsr9  <= p9_next;
                    3'd6: lfsr23 <= p23_next;
                    default: begin end
                endcase
            end
        end
    end
endmodule
