// B5 exhaustive codec + B6 generator -> RX PN checker closed-loop BIST.
`timescale 1ns/1ps
module tb_rx_loopback_bist;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    reg rst_n;
    // Exhaustive combinational codec
    reg [15:0] code_in;
    reg of_in, abp_en, rand_en;
    wire [15:0] enc_data, dec_data;
    wire enc_of, dec_of;
    adc_emi_scrambler #(.N_OUT(16)) u_enc (
        .data_in(code_in), .of_in(of_in), .abp_en(abp_en),
        .rand_en(rand_en), .data_out(enc_data), .of_out(enc_of));
    adc_rx_descrambler #(.N_OUT(16)) u_dec (
        .data_in(enc_data), .of_in(enc_of), .abp_en(abp_en),
        .rand_en(rand_en), .data_out(dec_data), .of_out(dec_of));

    // BIST generator -> checker
    reg restart;
    reg gen_valid;
    reg [2:0] outtest;
    reg [1:0] rx_mode;
    wire gen_valid_o, gen_of_o;
    wire [15:0] gen_data;
    wire chk_locked, chk_err_pulse;
    wire [31:0] chk_err_cnt, chk_checked_cnt;
    reg corrupt;
    wire [15:0] chk_data_in = corrupt ? (gen_data ^ 16'h0001) : gen_data;
    adc_bist_patgen #(.N_OUT(16)) u_gen (
        .clk(clk), .rst_n(rst_n), .clear(1'b0), .restart(restart),
        .in_valid(gen_valid), .data_in(16'h0000), .of_in(1'b0),
        .outtest(outtest), .user_pat(16'hC3A5),
        .out_valid(gen_valid_o), .data_out(gen_data), .of_out(gen_of_o));
    adc_rx_prbs_chk #(.N_OUT(16)) u_chk (
        .clk(clk), .rst_n(rst_n), .restart(restart),
        .in_valid(gen_valid_o), .data_in(chk_data_in), .mode(rx_mode),
        .locked(chk_locked), .err_pulse(chk_err_pulse),
        .err_cnt(chk_err_cnt), .checked_cnt(chk_checked_cnt));

    integer code, m, errs, i, err9, cnt9, err23, cnt23, lock9, lock23;
    integer err_before, cnt_before, lock_before;
    always @(posedge clk) begin
        #1;
        if (!rst_n) begin end
    end
    initial begin
        errs=0; rst_n=1'b1; code_in=0; of_in=0; abp_en=0; rand_en=0;
        restart=0; gen_valid=0; outtest=0; rx_mode=0; corrupt=0;
        #3; rst_n=1'b0; repeat(3) @(posedge clk);
        @(negedge clk); rst_n=1'b1;
        // 65,536 codes x four ABP/RAND modes, encoder->decoder identity.
        for (m=0; m<4; m=m+1) begin
            abp_en=m[0]; rand_en=m[1];
            for (code=0; code<65536; code=code+1) begin
                code_in=code[15:0]; of_in=code[0]^code[5]; #1;
                if (dec_data !== code_in || dec_of !== of_in) begin
                    if (errs < 8)
                        $display("[RX] codec mismatch code=%04h m=%0d dec=%04h",
                            code, m, dec_data);
                    errs=errs+1;
                end
            end
        end
        $display("[RX] exhaustive codec modes=4 codes=65536 errors=%0d", errs);

        // PN9: restart both, mode=01, outtest=5.
        @(negedge clk);
        outtest=3'd5; rx_mode=2'b01; restart=1; gen_valid=0;
        @(negedge clk); restart=0; gen_valid=1;
        for (i=0; i<600; i=i+1) @(posedge clk);
        @(negedge clk);        // keep gen_valid high for one corrupt word
        err_before=chk_err_cnt; cnt_before=chk_checked_cnt; lock_before=chk_locked;
        corrupt=1; gen_valid=1;
        @(posedge clk); #1;
        @(negedge clk); corrupt=0; gen_valid=0;
        @(posedge clk); #1;
        err9=chk_err_cnt; cnt9=chk_checked_cnt; lock9=chk_locked;
        $display("[RX] PN9 samples_checked=%0d errors=%0d locked=%0d",
            cnt9, err9, lock9);
        // Corrupt exactly one valid PN word after lock and check BER counter.
        if (chk_err_cnt !== err_before + 1) begin
            $display("[RX] PN9 injected error not counted (%0d -> %0d)",
                err_before, chk_err_cnt);
            errs=errs+1;
        end
        if (lock_before !== 1'b1 || err_before != 0 || cnt_before < 590) begin
            $display("[RX] PN9 lock/err/cnt gate failed");
            errs=errs+1;
        end
        $display("[RX] PN9 pre-inject checked=%0d errors=%0d locked=%0d", cnt_before, err_before, lock_before);

        // PN23: 100,000-word loopback BER.
        @(negedge clk);
        outtest=3'd6; rx_mode=2'b10; restart=1; gen_valid=0;
        @(negedge clk); restart=0; gen_valid=1;
        for (i=0; i<100000; i=i+1) @(posedge clk);
        @(negedge clk); gen_valid=0;
        @(posedge clk); #1;
        err23=chk_err_cnt; cnt23=chk_checked_cnt; lock23=chk_locked;
        $display("[RX] PN23 samples_checked=%0d errors=%0d locked=%0d",
            cnt23, err23, lock23);
        if (lock23 !== 1'b1 || err23 != 0 || cnt23 < 99990) errs=errs+1;

        $display("============================================================");
        $display("RX_LOOPBACK errors=%0d", errs);
        if (errs == 0) $display("RX_LOOPBACK_BIST_PASS");
        else $display("RX_LOOPBACK_BIST_FAIL");
        $finish;
    end
endmodule
