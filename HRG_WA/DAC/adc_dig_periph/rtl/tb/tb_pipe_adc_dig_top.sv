// Self-checking scoreboard: 12 MATLAB-frozen vectors x two parameterized DUTs.
`timescale 1ns/1ps
module tb_pipe_adc_dig_top;
    localparam integer MAXN = 200005;
    reg [31:0] inmem [0:MAXN-1];
    reg [63:0] expmem [0:MAXN-1];
    reg [15:0] cfgmem [0:15];
    string vdir;
    reg clk = 1'b0;
    always #5 clk = ~clk;
    integer total_errors = 0;
    integer total_samples = 0;
    integer vectors_run = 0;

    // ---------------- chip 0 signals ----------------
    reg rst0;
    reg in_valid0;
    reg [14:0] s1_code0;
    reg [13:0] sar_bits0;
    reg sar_done0, win_gate_in0, shdn0, oe0;
    reg [1:0] mode_pin0, lvds_pin0;
    reg dith_pin0, rand_pin0, dbg_we0;
    reg [7:0] dbg_addr0, dbg_wdata0;
    reg spi_cs_n0, spi_sclk0, spi_mosi0;
    wire spi_miso0;
    wire [15:0] out_data0, da_data0, db_data0;
    wire out_of0, out_valid0, da_of0, db_of0, da_oen0, db_oen0;
    wire clkouta0, clkoutb0, lvds_en0, term_on0, ddr_lvds0;
    wire [2:0] curr_sel0;
    wire ana_bg0, ana_core0, ana_dcs0, pad_oen0, dcs_locked0;
    wire [1:0] fsm_state0;
    wire [15:0] bubble_cnt0, done_miss0;
    wire of_sticky0, cal_conv0;
    wire signed [31:0] cal_alpha0;
    wire [31:0] cal_w10;
    wire [3:0] dco_out0;
    pipe_adc_dig_top #(.CHIP_ID(0), .WAKE_SLEEP_CLKS(4),
        .WAKE_NAP_CLKS(2), .DCS_LOCK_CLKS(2)) dut0 (
        .clk(clk), .rst_n(rst0), .in_valid(in_valid0), .s1_code(s1_code0),
        .sar_bits(sar_bits0), .sar_done(sar_done0), .win_gate_in(win_gate_in0),
        .shdn_i(shdn0), .oe_i(oe0), .mode_pin(mode_pin0), .lvds_pin(lvds_pin0),
        .dith_pin(dith_pin0), .rand_pin(rand_pin0),
        .spi_cs_n(spi_cs_n0), .spi_sclk(spi_sclk0), .spi_mosi(spi_mosi0),
        .spi_miso(spi_miso0), .dbg_we(dbg_we0), .dbg_addr(dbg_addr0),
        .dbg_wdata(dbg_wdata0), .out_data(out_data0), .out_of(out_of0),
        .out_valid(out_valid0), .da_data(da_data0), .db_data(db_data0),
        .da_of(da_of0), .db_of(db_of0), .da_oen(da_oen0), .db_oen(db_oen0),
        .clkouta(clkouta0), .clkoutb(clkoutb0), .lvds_mode_en(lvds_en0),
        .lvds_curr_sel(curr_sel0), .lvds_term_on(term_on0),
        .ddr_lvds_mode(ddr_lvds0), .ana_bg_en(ana_bg0),
        .ana_core_en(ana_core0), .ana_dcs_en(ana_dcs0), .pad_oen(pad_oen0),
        .dcs_locked(dcs_locked0), .fsm_state(fsm_state0),
        .bubble_err_cnt(bubble_cnt0), .done_miss_cnt(done_miss0),
        .of_sticky(of_sticky0), .cal_alpha_q16(cal_alpha0),
        .cal_w1_q16(cal_w10), .cal_converged(cal_conv0), .dco_dly_out(dco_out0)
    );
    wire [63:0] obs0 = {4'b0, 1'b1, ddr_lvds0, term_on0, curr_sel0,
        lvds_en0, db_oen0, da_oen0, db_of0, db_data0, da_of0, da_data0,
        out_of0, out_data0};

    // ---------------- chip 1 signals ----------------
    reg rst1;
    reg in_valid1;
    reg [14:0] s1_code1;
    reg [13:0] sar_bits1;
    reg sar_done1, win_gate_in1, shdn1, oe1;
    reg [1:0] mode_pin1, lvds_pin1;
    reg dith_pin1, rand_pin1, dbg_we1;
    reg [7:0] dbg_addr1, dbg_wdata1;
    reg spi_cs_n1, spi_sclk1, spi_mosi1;
    wire spi_miso1;
    wire [15:0] out_data1, da_data1, db_data1;
    wire out_of1, out_valid1, da_of1, db_of1, da_oen1, db_oen1;
    wire clkouta1, clkoutb1, lvds_en1, term_on1, ddr_lvds1;
    wire [2:0] curr_sel1;
    wire ana_bg1, ana_core1, ana_dcs1, pad_oen1, dcs_locked1;
    wire [1:0] fsm_state1;
    wire [15:0] bubble_cnt1, done_miss1;
    wire of_sticky1, cal_conv1;
    wire signed [31:0] cal_alpha1;
    wire [31:0] cal_w11;
    wire [3:0] dco_out1;
    pipe_adc_dig_top #(.CHIP_ID(1), .WAKE_SLEEP_CLKS(4),
        .WAKE_NAP_CLKS(2), .DCS_LOCK_CLKS(2)) dut1 (
        .clk(clk), .rst_n(rst1), .in_valid(in_valid1), .s1_code(s1_code1),
        .sar_bits(sar_bits1), .sar_done(sar_done1), .win_gate_in(win_gate_in1),
        .shdn_i(shdn1), .oe_i(oe1), .mode_pin(mode_pin1), .lvds_pin(lvds_pin1),
        .dith_pin(dith_pin1), .rand_pin(rand_pin1),
        .spi_cs_n(spi_cs_n1), .spi_sclk(spi_sclk1), .spi_mosi(spi_mosi1),
        .spi_miso(spi_miso1), .dbg_we(dbg_we1), .dbg_addr(dbg_addr1),
        .dbg_wdata(dbg_wdata1), .out_data(out_data1), .out_of(out_of1),
        .out_valid(out_valid1), .da_data(da_data1), .db_data(db_data1),
        .da_of(da_of1), .db_of(db_of1), .da_oen(da_oen1), .db_oen(db_oen1),
        .clkouta(clkouta1), .clkoutb(clkoutb1), .lvds_mode_en(lvds_en1),
        .lvds_curr_sel(curr_sel1), .lvds_term_on(term_on1),
        .ddr_lvds_mode(ddr_lvds1), .ana_bg_en(ana_bg1),
        .ana_core_en(ana_core1), .ana_dcs_en(ana_dcs1), .pad_oen(pad_oen1),
        .dcs_locked(dcs_locked1), .fsm_state(fsm_state1),
        .bubble_err_cnt(bubble_cnt1), .done_miss_cnt(done_miss1),
        .of_sticky(of_sticky1), .cal_alpha_q16(cal_alpha1),
        .cal_w1_q16(cal_w11), .cal_converged(cal_conv1), .dco_dly_out(dco_out1)
    );
    wire [63:0] obs1 = {4'b0, 1'b1, ddr_lvds1, term_on1, curr_sel1,
        lvds_en1, db_oen1, da_oen1, db_of1, db_data1, da_of1, da_data1,
        out_of1, out_data1};

    task automatic clear_inputs;
        begin
            in_valid0=0; s1_code0=0; sar_bits0=0; sar_done0=1; win_gate_in0=0;
            shdn0=0; oe0=0; mode_pin0=0; lvds_pin0=0; dith_pin0=0; rand_pin0=0;
            dbg_we0=0; dbg_addr0=0; dbg_wdata0=0;
            spi_cs_n0=1; spi_sclk0=0; spi_mosi0=0;
            in_valid1=0; s1_code1=0; sar_bits1=0; sar_done1=1; win_gate_in1=0;
            shdn1=0; oe1=0; mode_pin1=0; lvds_pin1=0; dith_pin1=0; rand_pin1=0;
            dbg_we1=0; dbg_addr1=0; dbg_wdata1=0;
            spi_cs_n1=1; spi_sclk1=0; spi_mosi1=0;
        end
    endtask

    task automatic reset_both;
        begin
            rst0=1'b1; rst1=1'b1; #1;
            rst0=1'b0; rst1=1'b0;
            repeat (4) @(posedge clk);
            @(negedge clk);
            rst0=1'b1; rst1=1'b1;
            @(negedge clk);
        end
    endtask

    task automatic run_vector(input string name, input integer chip,
                              input integer n, input integer lat);
        integer i, c, out_idx, errs, first_out, fd;
        reg [31:0] w;
        reg [63:0] obs, exp;
        string fn;
        begin
            clear_inputs();
            fn = {vdir, "/", name, ".cfg.hex"};
            $readmemh(fn, cfgmem);
            fn = {vdir, "/", name, ".in.hex"};
            $readmemh(fn, inmem);
            fn = {vdir, "/", name, ".exp.hex"};
            $readmemh(fn, expmem);
            errs = 0; out_idx = 0; first_out = -1;
            for (i = 0; i < 8; i = i + 1) begin
                @(negedge clk);
                if (chip == 0) begin
                    dbg_we0 = 1'b1;
                    dbg_addr0 = cfgmem[i][15:8];
                    dbg_wdata0 = cfgmem[i][7:0];
                end else begin
                    dbg_we1 = 1'b1;
                    dbg_addr1 = cfgmem[i][15:8];
                    dbg_wdata1 = cfgmem[i][7:0];
                end
            end
            @(negedge clk);
            dbg_we0 = 1'b0; dbg_we1 = 1'b0;
            repeat (2) @(negedge clk);
            for (c = 0; c < n + lat + 8; c = c + 1) begin
                @(negedge clk);
                if (c < n) begin
                    w = inmem[c];
                    if (chip == 0) begin
                        in_valid0 = w[0]; sar_done0 = w[1];
                        s1_code0 = w[16:2]; sar_bits0 = w[30:17];
                    end else begin
                        in_valid1 = w[0]; sar_done1 = w[1];
                        s1_code1 = w[16:2]; sar_bits1 = w[30:17];
                    end
                end else begin
                    in_valid0 = 1'b0; in_valid1 = 1'b0;
                end
                @(posedge clk); #1;
                if (chip == 0) begin
                    obs = obs0; exp = expmem[out_idx];
                    if (c >= lat-1 && c < lat-1+n) begin
                        if (first_out < 0) first_out = c;
                        if (out_valid0 !== 1'b1) begin
                            if (errs < 12)
                                $display("[VEC %s] ERR valid low c=%0d sample=%0d", name, c, out_idx);
                            errs = errs + 1;
                        end else if (obs !== exp) begin
                            if (errs < 12)
                                $display("[VEC %s] MISMATCH c=%0d sample=%0d exp=%016h obs=%016h d=%0d/%0d of=%0d/%0d",
                                    name, c, out_idx, exp, obs,
                                    (exp>>17)&16'hffff, obs[32:17],
                                    (exp>>16)&1, obs[16]);
                            errs = errs + 1;
                        end
                        out_idx = out_idx + 1;
                    end else if (out_valid0 !== 1'b0) begin
                        if (errs < 12)
                            $display("[VEC %s] ERR extra valid c=%0d", name, c);
                        errs = errs + 1;
                    end
                end else begin
                    obs = obs1; exp = expmem[out_idx];
                    if (c >= lat-1 && c < lat-1+n) begin
                        if (first_out < 0) first_out = c;
                        if (out_valid1 !== 1'b1) begin
                            if (errs < 12)
                                $display("[VEC %s] ERR valid low c=%0d sample=%0d", name, c, out_idx);
                            errs = errs + 1;
                        end else if (obs !== exp) begin
                            if (errs < 12)
                                $display("[VEC %s] MISMATCH c=%0d sample=%0d exp=%016h obs=%016h d=%0d/%0d of=%0d/%0d",
                                    name, c, out_idx, exp, obs,
                                    (exp>>17)&16'hffff, obs[32:17],
                                    (exp>>16)&1, obs[16]);
                            errs = errs + 1;
                        end
                        out_idx = out_idx + 1;
                    end else if (out_valid1 !== 1'b0) begin
                        if (errs < 12)
                            $display("[VEC %s] ERR extra valid c=%0d", name, c);
                        errs = errs + 1;
                    end
                end
            end
            if (out_idx != n) begin
                $display("[VEC %s] ERR expected count=%0d observed=%0d", name, n, out_idx);
                errs = errs + 1;
            end
            if (first_out != lat-1) begin
                $display("[VEC %s] ERR latency first_out=%0d expected=%0d", name, first_out, lat-1);
                errs = errs + 1;
            end
            if (chip == 0)
                $display("[VEC] %-34s chip=2255 n=%6d lat=%0d %s (alpha=%.6f w1q8=%.4f)",
                    name, n, lat, (errs==0)?"PASS":"FAIL",
                    $itor(cal_alpha0)/65536.0, $itor(cal_w10)/65536.0);
            else
                $display("[VEC] %-34s chip=2217 n=%6d lat=%0d %s (alpha=%.6f w1q8=%.4f)",
                    name, n, lat, (errs==0)?"PASS":"FAIL",
                    $itor(cal_alpha1)/65536.0, $itor(cal_w11)/65536.0);
            total_errors = total_errors + errs;
            total_samples = total_samples + n;
            vectors_run = vectors_run + 1;
        end
    endtask

    initial begin
        clear_inputs();
        rst0 = 1'b1; rst1 = 1'b1;
        if (!$value$plusargs("VDIR=%s", vdir))
            vdir = "vectors/regression";
        #1; rst0 = 1'b0; rst1 = 1'b0;
        repeat (5) @(posedge clk);
        @(negedge clk); rst0 = 1'b1; rst1 = 1'b1;
        reset_both();
        run_vector("v01_2255_oa_real_core", 0, 256, 5);
        reset_both();
        run_vector("v02_2255_pn9_demux", 0, 512, 5);
        reset_both();
        run_vector("v03_2255_abp_rand", 0, 1024, 5);
        reset_both();
        run_vector("v04_2255_tpdf_dwa", 0, 2048, 5);
        reset_both();
        run_vector("v05_2255_lms_alpha", 0, 8192, 5);
        reset_both();
        run_vector("v06_2255_pn23_lvds_gray", 0, 1024, 5);
        reset_both();
        run_vector("v07_2217_oa_real_core", 1, 64, 7);
        reset_both();
        run_vector("v08_2217_pn23_lvds", 1, 1024, 7);
        reset_both();
        run_vector("v09_2217_uniform_dwa_abp_rand", 1, 4096, 7);
        reset_both();
        run_vector("v10_2217_ramp_ddr_lvds", 1, 512, 7);
        reset_both();
        run_vector("v11_2217_lms_alpha_200k", 1, 200000, 7);
        reset_both();
        run_vector("v12_2217_custom_gray", 1, 512, 7);
        $display("============================================================");
        $display("SCOREBOARD vectors=%0d samples=%0d errors=%0d", vectors_run, total_samples, total_errors);
        if (total_errors == 0 && vectors_run == 12)
            $display("ALL_VECTORS_PASS");
        else
            $display("VECTOR_REGRESSION_FAIL");
        $finish;
    end
endmodule
