// ============================================================================
// RX Loopback & Self-Locking PRBS Scoreboard
//   1) Exhaustive 65,536 x 8 (ABP x RAND x Gray) TX->RX descrambler = 0 err
//   2) TRUE arbitrary-phase self-locking PN9 & PN23 test (offsets 0,17,137,500)
//   3) 100,000-word PN23 zero-BER + fault-injection detection & unlock test!
// ============================================================================
`timescale 1ns/1ps
module tb_rx_loopback_bist;
    reg clk = 1'b0; always #4 clk = ~clk;
    reg rst_n;

    // 1. Exhaustive B5 + adc_rx_descrambler
    reg [15:0] tx_in;
    reg tx_of, abp_en, rand_en, gray_en, twoscomp;
    wire [15:0] gray_in = gray_en ? (tx_in ^ (tx_in >> 1)) : tx_in;
    wire [15:0] scr_out;
    wire scr_of;
    wire [15:0] rx_raw;
    wire signed [15:0] rx_signed;
    wire rx_of;

    adc_emi_scrambler #(.N_OUT(16)) u_b5 (
        .data_in(gray_in), .of_in(tx_of), .abp_en(abp_en), .rand_en(rand_en),
        .data_out(scr_out), .of_out(scr_of)
    );
    adc_rx_descrambler #(.N_OUT(16)) u_rx_d (
        .data_in(scr_out), .of_in(scr_of), .abp_en(abp_en), .rand_en(rand_en),
        .gray_en(gray_en), .twoscomp(twoscomp),
        .data_raw_out(rx_raw), .data_signed_out(rx_signed), .of_out(rx_of)
    );

    // 2. B6 TX + Self-Locking adc_rx_prbs_chk
    reg        tx_v, rx_v, tx_rst_p, rx_rst_p;
    reg [2:0]  outtest;
    wire       b6_ov, b6_of;
    wire [15:0] b6_d;
    reg [15:0] fault_mask;
    reg [1:0]  chk_mode;
    wire       locked, err_p;
    wire [31:0] err_cnt, chk_cnt;

    adc_bist_patgen #(.N_OUT(16)) u_b6 (
        .clk(clk), .rst_n(rst_n), .clear(1'b0), .restart(tx_rst_p),
        .in_valid(tx_v), .data_in(16'd0), .of_in(1'b0),
        .outtest(outtest), .user_pat(16'hA55A),
        .out_valid(b6_ov), .data_out(b6_d), .of_out(b6_of)
    );
    adc_rx_prbs_chk #(.N_OUT(16)) u_chk (
        .clk(clk), .rst_n(rst_n), .restart(rx_rst_p),
        .in_valid(b6_ov & rx_v), .data_in(b6_d ^ fault_mask),
        .mode(chk_mode), .locked(locked), .err_pulse(err_p),
        .err_cnt(err_cnt), .checked_cnt(chk_cnt)
    );

    integer errs = 0, codec_errs = 0, c, m, off, k;
    integer offsets [0:3];
    reg signed [15:0] exp_s;

    initial begin
        offsets[0]=0; offsets[1]=17; offsets[2]=137; offsets[3]=500;
        rst_n=0; tx_v=0; rx_v=0; tx_rst_p=0; rx_rst_p=0;
        outtest=0; fault_mask=0; chk_mode=0;
        tx_in=0; tx_of=0; abp_en=0; rand_en=0; gray_en=0; twoscomp=1;

        // Part A: Exhaustive 65,536 x 8 modes
        for (m = 0; m < 8; m = m + 1) begin
            abp_en = m[0]; rand_en = m[1]; gray_en = m[2]; twoscomp = 1'b1;
            for (c = 0; c < 65536; c = c + 1) begin
                tx_in = c[15:0]; tx_of = c[0]; #1;
                exp_s = c[15:0];
                if (rx_signed !== exp_s || rx_of !== tx_of) begin
                    codec_errs = codec_errs + 1;
                    if (codec_errs <= 8)
                        $display("[RX CODEC] ERR m=%0d c=%04h got=%04h", m, c, rx_signed);
                end
            end
        end
        $display("[RX] exhaustive codec modes=8 codes=65536 errors=%0d", codec_errs);
        errs = errs + codec_errs;

        // Part B: Arbitrary-phase self-locking PN9 (offsets 0, 17, 137, 500)
        repeat (4) @(posedge clk);
        @(negedge clk); rst_n = 1;
        for (off = 0; off < 4; off = off + 1) begin
            @(negedge clk); tx_rst_p=1; rx_rst_p=1; tx_v=0; rx_v=0; fault_mask=0;
            @(posedge clk); @(negedge clk); tx_rst_p=0; rx_rst_p=0;
            outtest = 3'd5; chk_mode = 2'b01; tx_v = 1; rx_v = 0;
            // Advance TX by arbitrary phase offset BEFORE enabling RX!
            repeat (offsets[off]) @(posedge clk);
            @(negedge clk); rx_v = 1;
            repeat (600) @(posedge clk); #1;
            if (!locked || err_cnt !== 0 || chk_cnt < 580) begin
                $display("[RX PN9] FAIL offset=%0d locked=%b err=%0d chk=%0d",
                    offsets[off], locked, err_cnt, chk_cnt);
                errs = errs + 1;
            end
            // Inject 1 single-word bit flip -> err_cnt must become 1, stay locked!
            @(negedge clk); fault_mask = 16'h0080; @(posedge clk);
            @(negedge clk); fault_mask = 16'h0000; repeat (2) @(posedge clk); #1;
            if (!locked || err_cnt !== 1) begin
                $display("[RX PN9] Single-fault check FAIL offset=%0d locked=%b err=%0d",
                    offsets[off], locked, err_cnt);
                errs = errs + 1;
            end
            // Inject 4 consecutive errors -> must drop lock!
            @(negedge clk); fault_mask = 16'hFFFF; repeat (4) @(posedge clk);
            @(negedge clk); fault_mask = 16'h0000; @(posedge clk); #1;
            if (locked) begin
                $display("[RX PN9] Burst-fault did not drop lock! offset=%0d", offsets[off]);
                errs = errs + 1;
            end
            // Verify autonomous re-lock!
            repeat (12) @(posedge clk); #1;
            if (!locked) begin
                $display("[RX PN9] Autonomous re-lock FAIL offset=%0d", offsets[off]);
                errs = errs + 1;
            end
        end
        $display("[RX] PN9 self-lock x4 phases (0/17/137/500) + fault/relock: errs=%0d", errs);

        // Part C: Arbitrary-phase self-locking PN23 (offset=137) + 100,000-word zero BER
        @(negedge clk); tx_rst_p=1; rx_rst_p=1; tx_v=0; rx_v=0; fault_mask=0;
        @(posedge clk); @(negedge clk); tx_rst_p=0; rx_rst_p=0;
        outtest = 3'd6; chk_mode = 2'b10; tx_v = 1; rx_v = 0;
        repeat (137) @(posedge clk);
        @(negedge clk); rx_v = 1;
        repeat (100020) @(posedge clk); #1;
        $display("[RX] PN23 mid-stream(off=137) locked=%b checked=%0d errors=%0d",
            locked, chk_cnt, err_cnt);
        if (!locked || err_cnt !== 0 || chk_cnt < 100000) errs = errs + 1;

        $display("============================================================");
        $display("RX_LOOPBACK errors=%0d", errs);
        if (errs == 0) $display("RX_LOOPBACK_BIST_PASS");
        else           $display("RX_LOOPBACK_BIST_FAIL");
        $finish;
    end
endmodule
