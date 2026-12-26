// Parallel PN9/PN23 checker for BIST loopback; lock after 4 clean words.
module adc_rx_prbs_chk #(
    parameter N_OUT = 16
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               restart,
    input  wire               in_valid,
    input  wire [N_OUT-1:0]   data_in,
    input  wire [1:0]         mode,          // 01=PN9, 10=PN23
    output reg                locked,
    output reg                err_pulse,
    output reg  [31:0]        err_cnt,
    output reg  [31:0]        checked_cnt
);
    reg [8:0] lfsr9;
    reg [22:0] lfsr23;
    reg [2:0] good_run;
    wire [N_OUT+8:0] p9full;
    wire [N_OUT+22:0] p23full;
    assign p9full = pn9_word(lfsr9);
    assign p23full = pn23_word(lfsr23);
    wire [N_OUT-1:0] p9w = p9full[N_OUT-1:0];
    wire [N_OUT-1:0] p23w = p23full[N_OUT-1:0];
    wire [8:0] n9 = p9full[N_OUT+8:N_OUT];
    wire [22:0] n23 = p23full[N_OUT+22:N_OUT];
    wire [N_OUT-1:0] exp_word = (mode == 2'b01) ? p9w :
                                (mode == 2'b10) ? p23w : {N_OUT{1'b0}};
    always @(posedge clk) begin
        if (!rst_n) begin
            lfsr9 <= 9'h092; lfsr23 <= 23'h003AFF;
            locked <= 1'b0; err_pulse <= 1'b0; err_cnt <= 32'd0;
            checked_cnt <= 32'd0; good_run <= 3'd0;
        end else if (restart) begin
            lfsr9 <= 9'h092; lfsr23 <= 23'h003AFF;
            locked <= 1'b0; err_pulse <= 1'b0; err_cnt <= 32'd0;
            checked_cnt <= 32'd0; good_run <= 3'd0;
        end else begin
            err_pulse <= 1'b0;
            if (in_valid && (mode == 2'b01 || mode == 2'b10)) begin
                checked_cnt <= checked_cnt + 32'd1;
                if (data_in != exp_word) begin
                    err_pulse <= 1'b1;
                    err_cnt <= err_cnt + 32'd1;
                    good_run <= 3'd0;
                    locked <= 1'b0;
                end else if (good_run >= 3'd3) begin
                    locked <= 1'b1;
                end else begin
                    good_run <= good_run + 3'd1;
                end
                if (mode == 2'b01) lfsr9 <= n9;
                else lfsr23 <= n23;
            end
        end
    end
    function [N_OUT+8:0] pn9_word;
        input [8:0] st;
        integer i; reg [8:0] s; reg [N_OUT-1:0] w; reg bitout; reg fb;
        begin
            s=st; w={N_OUT{1'b0}};
            for(i=0;i<N_OUT;i=i+1) begin
                bitout=s[8]; w={w[N_OUT-2:0],bitout}; fb=s[8]^s[4]; s={s[7:0],fb};
            end
            pn9_word={s,w};
        end
    endfunction
    function [N_OUT+22:0] pn23_word;
        input [22:0] st;
        integer i; reg [22:0] s; reg [N_OUT-1:0] w; reg bitout; reg fb;
        begin
            s=st; w={N_OUT{1'b0}};
            for(i=0;i<N_OUT;i=i+1) begin
                bitout=s[22]; w={w[N_OUT-2:0],bitout}; fb=s[22]^s[17]; s={s[21:0],fb};
            end
            pn23_word={s,w};
        end
    endfunction
endmodule
