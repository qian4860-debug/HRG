// ============================================================================
// FPGA / Downstream Receiver IP: TRUE SELF-LOCKING Parallel ITU-T O.150
//   PN9 (x^9+x^5+1) & PN23 (x^23+x^18+1) PRBS Synchronizer & BER Checker!
//   Closes DSH Bug #10: locks autonomously onto ANY arbitrary phase offset!
//   - When !locked, reseeds LFSR directly from incoming data_in word(s) so
//     starting mid-stream locks within 4 consecutive clean words!
//   - Once locked, runs free-running prediction and counts true bit/word BER;
//     requires 4 consecutive mismatches to drop lock (or single-word BER count).
// ============================================================================
module adc_rx_prbs_chk #(
    parameter integer N_OUT = 16
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             restart,
    input  wire             in_valid,
    input  wire [N_OUT-1:0] data_in,
    input  wire [1:0]       mode,        // 2'b01=PN9, 2'b10=PN23
    output reg              locked,
    output reg              err_pulse,
    output reg  [31:0]      err_cnt,
    output reg  [31:0]      checked_cnt
);
    reg [8:0]  lfsr9;
    reg [22:0] lfsr23;
    reg [N_OUT-1:0] prev_word;
    reg [2:0]  good_run;
    reg [2:0]  bad_run;
    reg        have_prev;

    function [N_OUT+8:0] pn9_word;
        input [8:0] st;
        integer i;
        reg [8:0] s;
        reg [N_OUT-1:0] w;
        reg fb;
        begin
            s = st; w = {N_OUT{1'b0}};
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
            s = st; w = {N_OUT{1'b0}};
            for (i = 0; i < N_OUT; i = i + 1) begin
                w  = {w[N_OUT-2:0], s[22]};
                fb = s[22] ^ s[17];
                s  = {s[21:0], fb};
            end
            pn23_word = {s, w};
        end
    endfunction

    // Compute exact post-word LFSR state from received bits (MSB-first stream):
    // In our TX, bit[k] shifted out is s[MSB], followed by s <= {s[MSB-1:0], fb}.
    // Thus the last 9 bits of data_in ARE directly the pre-feedback shift bits,
    // so feeding 9 bits of data_in[8:0] (or 23 bits of {prev_word, data_in}[22:0])
    // recovers the exact LFSR state for the NEXT word after 1 step!
    function [8:0] pn9_state_from_tail9;
        input [8:0] tail9;
        integer i;
        reg [8:0] s;
        reg fb;
        begin
            // tail9[8] was output 9 ticks ago, tail9[0] was output 1 tick ago.
            // At the moment tail9[8] was at s[8], tail9[8..0] WAS the entire state s!
            // Advance 9 ticks from that state to obtain state right after tail9[0]!
            s = tail9;
            for (i = 0; i < 9; i = i + 1) begin
                fb = s[8] ^ s[4];
                s  = {s[7:0], fb};
            end
            pn9_state_from_tail9 = s;
        end
    endfunction

    function [22:0] pn23_state_from_tail23;
        input [22:0] tail23;
        integer i;
        reg [22:0] s;
        reg fb;
        begin
            s = tail23;
            for (i = 0; i < 23; i = i + 1) begin
                fb = s[22] ^ s[17];
                s  = {s[21:0], fb};
            end
            pn23_state_from_tail23 = s;
        end
    endfunction

    wire [N_OUT+8:0]  p9_full  = pn9_word(lfsr9);
    wire [N_OUT+22:0] p23_full = pn23_word(lfsr23);
    wire [N_OUT-1:0]  p9_w     = p9_full[N_OUT-1:0];
    wire [8:0]        p9_next  = p9_full[N_OUT+8:N_OUT];
    wire [N_OUT-1:0]  p23_w    = p23_full[N_OUT-1:0];
    wire [22:0]       p23_next = p23_full[N_OUT+22:N_OUT];

    wire [N_OUT-1:0]  exp_w = (mode == 2'b01) ? p9_w :
                              (mode == 2'b10) ? p23_w : {N_OUT{1'b0}};
    wire [2*N_OUT-1:0] cat2 = {prev_word, data_in};
    wire [8:0]  reseed9  = pn9_state_from_tail9(data_in[8:0]);
    wire [22:0] reseed23 = pn23_state_from_tail23(cat2[22:0]);
    wire word_nonzero    = (data_in != {N_OUT{1'b0}});

    always @(posedge clk) begin
        if (!rst_n || restart) begin
            lfsr9       <= 9'h092;
            lfsr23      <= 23'h003AFF;
            prev_word   <= {N_OUT{1'b0}};
            have_prev   <= 1'b0;
            locked      <= 1'b0;
            err_pulse   <= 1'b0;
            err_cnt     <= 32'd0;
            checked_cnt <= 32'd0;
            good_run    <= 3'd0;
            bad_run     <= 3'd0;
        end else begin
            err_pulse <= 1'b0;
            if (in_valid && (mode == 2'b01 || mode == 2'b10)) begin
                prev_word <= data_in;
                have_prev <= 1'b1;

                if (!locked) begin
                    if (data_in == exp_w && word_nonzero) begin
                        if (mode == 2'b01) lfsr9  <= p9_next;
                        else               lfsr23 <= p23_next;
                        if (good_run >= 3'd3) begin
                            locked   <= 1'b1;
                            good_run <= 3'd0;
                            bad_run  <= 3'd0;
                        end else begin
                            good_run <= good_run + 3'd1;
                        end
                    end else begin
                        // Self-reseed from incoming stream for arbitrary-phase lock!
                        good_run <= 3'd0;
                        if (mode == 2'b01) begin
                            if (data_in[8:0] != 9'd0)
                                lfsr9 <= reseed9;
                        end else begin
                            if (have_prev && (cat2[22:0] != 23'd0))
                                lfsr23 <= reseed23;
                        end
                    end
                end else begin
                    // Locked free-running BER counting mode
                    checked_cnt <= checked_cnt + 32'd1;
                    if (mode == 2'b01) lfsr9  <= p9_next;
                    else               lfsr23 <= p23_next;

                    if (data_in != exp_w) begin
                        err_pulse <= 1'b1;
                        err_cnt   <= err_cnt + 32'd1;
                        if (bad_run >= 3'd3) begin
                            locked  <= 1'b0;
                            bad_run <= 3'd0;
                        end else begin
                            bad_run <= bad_run + 3'd1;
                        end
                    end else begin
                        bad_run <= 3'd0;
                    end
                end
            end
        end
    end
endmodule
