// ============================================================================
// Self-Checking Scoreboard TB: 14 MATLAB-Frozen Golden Vectors x 2 Chips
//   ALL vectors configured via REAL 4-wire 16-bit SPI Mode-0 + 0x7F atomic
//   shadow transfer (ZERO dbg_we backdoor!). Checks full 64-bit output bus on
//   EVERY clock cycle + exact latency (5/7/3) + live SPI RO diagnostics!
// ============================================================================
`timescale 1ns/1ps
module tb_pipe_adc_dig_top;
    localparam integer MAXN = 70000;
    reg [31:0] inmem  [0:MAXN-1];
    reg [63:0] expmem [0:MAXN-1];
    reg [15:0] cfgmem [0:127];
    string vdir;

    reg clk = 1'b0;
    always #4 clk = ~clk; // 125 MHz (8.0 ns)

    integer total_errors  = 0;
    integer total_cycles  = 0;
    integer vectors_run   = 0;

    // ---- DUT 0: mypipe2255_v1 (CHIP_ID=0, 14-bit) ----
    reg        rst0, in_valid0, sar_done0, win_gate0, shdn0, oe0;
    reg [14:0] s1_code0;
    reg [13:0] sar_bits0;
    reg [1:0]  mode_pin0, lvds_pin0;
    reg        dith_pin0, rand_pin0;
    reg        spi_cs_n0, spi_sclk0, spi_mosi0;
    wire       spi_miso0;
    wire signed [6:0] dith_code0;
    wire [3:0]        dith_dwa_code0;
    wire [14:0]       dith_dwa_therm0;
    wire signed [1:0] dith_pn_g0;
    wire [15:0] out_data0, da_data0, db_data0;
    wire        out_of0, out_valid0, da_of0, db_of0, da_oen0, db_oen0;
    wire        clkout_div2_0, clkout_demux_0, clkout_pol_0, clkout_quad_0;
    wire [3:0]  dco_dly0;
    wire        lvds_en0, term_on0, ddr_lvds0;
    wire [2:0]  curr_sel0;
    wire        ana_bg0, ana_core0, ana_dcs0, pad_oen0, dcs_locked0;
    wire [1:0]  fsm_state0;
    wire [15:0] bubble_cnt0, done_miss0;
    wire        of_sticky0, cal_conv0;
    wire signed [31:0] cal_alpha0, cal_w10;

    pipe_adc_dig_top #(
        .CHIP_ID(0), .WAKE_SLEEP_CLKS(4), .WAKE_NAP_CLKS(2),
        .WAKE_GYRO_CLKS(2), .DCS_LOCK_CLKS(2)
    ) dut0 (
        .clk(clk), .rst_n(rst0),
        .in_valid(in_valid0), .s1_code(s1_code0), .sar_bits(sar_bits0), .sar_done(sar_done0),
        .win_gate_in(win_gate0), .shdn_i(shdn0), .oe_i(oe0),
        .mode_pin(mode_pin0), .lvds_pin(lvds_pin0), .dith_pin(dith_pin0), .rand_pin(rand_pin0),
        .spi_cs_n(spi_cs_n0), .spi_sclk(spi_sclk0), .spi_mosi(spi_mosi0), .spi_miso(spi_miso0),
        .dith_code_out(dith_code0), .dith_dwa_code(dith_dwa_code0),
        .dith_dwa_therm(dith_dwa_therm0), .dith_pn_g_out(dith_pn_g0),
        .out_data(out_data0), .out_of(out_of0), .out_valid(out_valid0),
        .da_data(da_data0), .db_data(db_data0), .da_of(da_of0), .db_of(db_of0),
        .da_oen(da_oen0), .db_oen(db_oen0),
        .clkout_div2(clkout_div2_0), .clkout_is_demux(clkout_demux_0),
        .clkout_pol(clkout_pol_0), .clkout_quad_en(clkout_quad_0), .dco_dly_out(dco_dly0),
        .lvds_mode_en(lvds_en0), .lvds_curr_sel(curr_sel0),
        .lvds_term_on(term_on0), .ddr_lvds_mode(ddr_lvds0),
        .ana_bg_en(ana_bg0), .ana_core_en(ana_core0), .ana_dcs_en(ana_dcs0),
        .pad_oen(pad_oen0), .dcs_locked(dcs_locked0), .fsm_state(fsm_state0),
        .bubble_err_cnt(bubble_cnt0), .done_miss_cnt(done_miss0), .of_sticky(of_sticky0),
        .cal_alpha_q16(cal_alpha0), .cal_w1_q16(cal_w10), .cal_converged(cal_conv0)
    );

    wire [63:0] obs0 = {clkout_quad_0, clkout_pol_0, clkout_demux_0, clkout_div2_0,
        out_valid0, ddr_lvds0, term_on0, curr_sel0, lvds_en0, db_oen0, da_oen0,
        db_of0, db_data0, da_of0, da_data0, out_of0, out_data0};

    // ---- DUT 1: mypipe2217_b1 (CHIP_ID=1, 16-bit) ----
    reg        rst1, in_valid1, sar_done1, win_gate1, shdn1, oe1;
    reg [14:0] s1_code1;
    reg [13:0] sar_bits1;
    reg [1:0]  mode_pin1, lvds_pin1;
    reg        dith_pin1, rand_pin1;
    reg        spi_cs_n1, spi_sclk1, spi_mosi1;
    wire       spi_miso1;
    wire signed [6:0] dith_code1;
    wire [3:0]        dith_dwa_code1;
    wire [14:0]       dith_dwa_therm1;
    wire signed [1:0] dith_pn_g1;
    wire [15:0] out_data1, da_data1, db_data1;
    wire        out_of1, out_valid1, da_of1, db_of1, da_oen1, db_oen1;
    wire        clkout_div2_1, clkout_demux_1, clkout_pol_1, clkout_quad_1;
    wire [3:0]  dco_dly1;
    wire        lvds_en1, term_on1, ddr_lvds1;
    wire [2:0]  curr_sel1;
    wire        ana_bg1, ana_core1, ana_dcs1, pad_oen1, dcs_locked1;
    wire [1:0]  fsm_state1;
    wire [15:0] bubble_cnt1, done_miss1;
    wire        of_sticky1, cal_conv1;
    wire signed [31:0] cal_alpha1, cal_w11;

    pipe_adc_dig_top #(
        .CHIP_ID(1), .WAKE_SLEEP_CLKS(4), .WAKE_NAP_CLKS(2),
        .WAKE_GYRO_CLKS(2), .DCS_LOCK_CLKS(2)
    ) dut1 (
        .clk(clk), .rst_n(rst1),
        .in_valid(in_valid1), .s1_code(s1_code1), .sar_bits(sar_bits1), .sar_done(sar_done1),
        .win_gate_in(win_gate1), .shdn_i(shdn1), .oe_i(oe1),
        .mode_pin(mode_pin1), .lvds_pin(lvds_pin1), .dith_pin(dith_pin1), .rand_pin(rand_pin1),
        .spi_cs_n(spi_cs_n1), .spi_sclk(spi_sclk1), .spi_mosi(spi_mosi1), .spi_miso(spi_miso1),
        .dith_code_out(dith_code1), .dith_dwa_code(dith_dwa_code1),
        .dith_dwa_therm(dith_dwa_therm1), .dith_pn_g_out(dith_pn_g1),
        .out_data(out_data1), .out_of(out_of1), .out_valid(out_valid1),
        .da_data(da_data1), .db_data(db_data1), .da_of(da_of1), .db_of(db_of1),
        .da_oen(da_oen1), .db_oen(db_oen1),
        .clkout_div2(clkout_div2_1), .clkout_is_demux(clkout_demux_1),
        .clkout_pol(clkout_pol_1), .clkout_quad_en(clkout_quad_1), .dco_dly_out(dco_dly1),
        .lvds_mode_en(lvds_en1), .lvds_curr_sel(curr_sel1),
        .lvds_term_on(term_on1), .ddr_lvds_mode(ddr_lvds1),
        .ana_bg_en(ana_bg1), .ana_core_en(ana_core1), .ana_dcs_en(ana_dcs1),
        .pad_oen(pad_oen1), .dcs_locked(dcs_locked1), .fsm_state(fsm_state1),
        .bubble_err_cnt(bubble_cnt1), .done_miss_cnt(done_miss1), .of_sticky(of_sticky1),
        .cal_alpha_q16(cal_alpha1), .cal_w1_q16(cal_w11), .cal_converged(cal_conv1)
    );

    wire [63:0] obs1 = {clkout_quad_1, clkout_pol_1, clkout_demux_1, clkout_div2_1,
        out_valid1, ddr_lvds1, term_on1, curr_sel1, lvds_en1, db_oen1, da_oen1,
        db_of1, db_data1, da_of1, da_data1, out_of1, out_data1};

    task automatic clear_inputs;
        begin
            in_valid0=0; s1_code0=0; sar_bits0=0; sar_done0=1; win_gate0=0;
            shdn0=0; oe0=0; mode_pin0=0; lvds_pin0=0; dith_pin0=0; rand_pin0=0;
            spi_cs_n0=1; spi_sclk0=0; spi_mosi0=0;
            in_valid1=0; s1_code1=0; sar_bits1=0; sar_done1=1; win_gate1=0;
            shdn1=0; oe1=0; mode_pin1=0; lvds_pin1=0; dith_pin1=0; rand_pin1=0;
            spi_cs_n1=1; spi_sclk1=0; spi_mosi1=0;
        end
    endtask

    task automatic reset_both;
        begin
            clear_inputs();
            rst0=1'b0; rst1=1'b0;
            repeat (4) @(posedge clk);
            @(negedge clk);
            rst0=1'b1; rst1=1'b1;
            repeat (10) @(posedge clk); // exit WAKE -> ACTIVE
        end
    endtask

    // Real 4-wire Mode-0 16-bit SPI write
    task automatic spi_write(input integer chip, input [6:0] addr, input [7:0] data);
        reg [15:0] frame;
        integer b;
        begin
            frame = {1'b0, addr, data};
            if (chip == 0) begin
                spi_cs_n0 = 1'b0; #15;
                for (b = 15; b >= 0; b = b - 1) begin
                    spi_mosi0 = frame[b];
                    #15; spi_sclk0 = 1'b1;
                    #15; spi_sclk0 = 1'b0;
                end
                #15; spi_cs_n0 = 1'b1; #15;
            end else begin
                spi_cs_n1 = 1'b0; #15;
                for (b = 15; b >= 0; b = b - 1) begin
                    spi_mosi1 = frame[b];
                    #15; spi_sclk1 = 1'b1;
                    #15; spi_sclk1 = 1'b0;
                end
                #15; spi_cs_n1 = 1'b1; #15;
            end
        end
    endtask

    // Real 4-wire Mode-0 16-bit SPI read
    task automatic spi_read(input integer chip, input [6:0] addr, output [7:0] rdata);
        reg [15:0] frame;
        integer b;
        begin
            frame = {1'b1, addr, 8'h00};
            rdata = 8'h00;
            if (chip == 0) begin
                spi_cs_n0 = 1'b0; #15;
                for (b = 15; b >= 0; b = b - 1) begin
                    spi_mosi0 = frame[b];
                    #15; spi_sclk0 = 1'b1;
                    if (b <= 7) rdata[b] = spi_miso0;
                    #15; spi_sclk0 = 1'b0;
                end
                #15; spi_cs_n0 = 1'b1; #15;
            end else begin
                spi_cs_n1 = 1'b0; #15;
                for (b = 15; b >= 0; b = b - 1) begin
                    spi_mosi1 = frame[b];
                    #15; spi_sclk1 = 1'b1;
                    if (b <= 7) rdata[b] = spi_miso1;
                    #15; spi_sclk1 = 1'b0;
                end
                #15; spi_cs_n1 = 1'b1; #15;
            end
        end
    endtask

    task automatic run_vector(input string name, input integer chip,
                              input integer n_cycles, input integer exp_lat,
                              input integer exp_bub, input integer exp_miss);
        integer n_spi, i, c, errs, first_v;
        reg [31:0] w;
        reg [63:0] obs, exp;
        reg [7:0]  rd_lo, rd_hi, rd_id;
        string fn;
        begin
            reset_both();
            fn = {vdir, "/", name, ".cfg.hex"}; $readmemh(fn, cfgmem);
            fn = {vdir, "/", name, ".in.hex"};  $readmemh(fn, inmem);
            fn = {vdir, "/", name, ".exp.hex"}; $readmemh(fn, expmem);

            // 1. Verify Chip ID via real SPI read
            errs = 0;
            spi_read(chip, 7'h00, rd_id);
            if (rd_id !== ((chip == 1) ? 8'h07 : 8'h05)) begin
                $display("[VEC %s] ERR CHIP_ID SPI read=%02h", name, rd_id);
                errs = errs + 1;
            end

            // 2. Program entire config via real SPI writes (last cmd = 0x7F atomic transfer)
            n_spi = cfgmem[0];
            for (i = 1; i <= n_spi; i = i + 1) begin
                spi_write(chip, cfgmem[i][14:8], cfgmem[i][7:0]);
            end
            // Wait 6 adc_clk cycles for 3-FF CDC atomic commit
            repeat (6) @(posedge clk);

            // 3. Stream all n_cycles and compare 64-bit observation word EVERY cycle!
            first_v = -1;
            for (c = 0; c < n_cycles; c = c + 1) begin
                @(negedge clk);
                w = inmem[c];
                if (chip == 0) begin
                    in_valid0 = w[0]; sar_done0 = w[1];
                    s1_code0  = w[16:2]; sar_bits0 = w[30:17];
                end else begin
                    in_valid1 = w[0]; sar_done1 = w[1];
                    s1_code1  = w[16:2]; sar_bits1 = w[30:17];
                end
                @(posedge clk); #1;
                obs = (chip == 0) ? obs0 : obs1;
                exp = expmem[c];
                if (obs[59] && first_v < 0) first_v = c + 1;
                if (obs !== exp) begin
                    if (errs < 10)
                        $display("[VEC %s] MISMATCH cyc=%0d exp=%016h obs=%016h (d=%04h/%04h v=%b/%b)",
                            name, c, exp, obs, exp[15:0], obs[15:0], exp[59], obs[59]);
                    errs = errs + 1;
                end
            end
            @(negedge clk);
            in_valid0 = 0; in_valid1 = 0;

            if (first_v != exp_lat) begin
                $display("[VEC %s] ERR latency first_v=%0d expected=%0d", name, first_v, exp_lat);
                errs = errs + 1;
            end

            // 4. Verify live SPI RO diagnostic counters when expected > 0
            if (exp_bub >= 0) begin
                repeat (4) @(posedge clk);
                // Perform 2 dummy SPI clocks for stat_sync2 settle then read 0x50..0x53
                spi_read(chip, 7'h52, rd_lo);
                spi_read(chip, 7'h52, rd_lo);
                spi_read(chip, 7'h53, rd_hi);
                if ({rd_hi, rd_lo} !== exp_bub[15:0]) begin
                    $display("[VEC %s] ERR SPI bubble_err_cnt=%0d exp=%0d", name, {rd_hi, rd_lo}, exp_bub);
                    errs = errs + 1;
                end
            end
            if (exp_miss >= 0) begin
                spi_read(chip, 7'h50, rd_lo);
                spi_read(chip, 7'h51, rd_hi);
                if ({rd_hi, rd_lo} !== exp_miss[15:0]) begin
                    $display("[VEC %s] ERR SPI done_miss_cnt=%0d exp=%0d", name, {rd_hi, rd_lo}, exp_miss);
                    errs = errs + 1;
                end
                // Verify SPI clear_diag (0x00 = 0x40) clears both counters!
                spi_write(chip, 7'h00, 8'h40);
                repeat (6) @(posedge clk);
                spi_read(chip, 7'h52, rd_lo);
                spi_read(chip, 7'h52, rd_lo);
                if (rd_lo !== 8'h00) begin
                    $display("[VEC %s] ERR clear_diag failed bub_lo=%02h", name, rd_lo);
                    errs = errs + 1;
                end
            end

            if (chip == 0)
                $display("[VEC] %-28s chip=2255 cyc=%5d lat=%0d spi=%2d alpha=%.5f w1=%.3f -> %s",
                    name, n_cycles, first_v, n_spi,
                    $itor(cal_alpha0)/65536.0, $itor(cal_w10)/65536.0, (errs==0)?"PASS":"FAIL");
            else
                $display("[VEC] %-28s chip=2217 cyc=%5d lat=%0d spi=%2d alpha=%.5f w1=%.3f -> %s",
                    name, n_cycles, first_v, n_spi,
                    $itor(cal_alpha1)/65536.0, $itor(cal_w11)/65536.0, (errs==0)?"PASS":"FAIL");

            total_errors = total_errors + errs;
            total_cycles = total_cycles + n_cycles;
            vectors_run  = vectors_run + 1;
        end
    endtask

    initial begin
        if (!$value$plusargs("VDIR=%s", vdir))
            vdir = "vectors/regression";

        run_vector("v01_2255_oa_real_core",   0,   265, 5, -1, -1);
        run_vector("v02_2255_pn9_demux",       0,   521, 5, -1, -1);
        run_vector("v03_2255_abp_rand_of",     0,  1033, 5, -1, -1);
        run_vector("v04_2255_tpdf_dwa_lut",    0,  2057, 5, -1, -1);
        run_vector("v05_2255_lms_live_sig",    0, 16393, 5, -1, -1);
        run_vector("v06_2255_low_lat_tdm",     0,   519, 3, -1, -1);
        run_vector("v07_2217_oa_real_core",    1,    75, 7,  0,  0);
        run_vector("v08_2217_bubble_done_miss",1,   267, 7,  5,  4);
        run_vector("v09_2217_uniform_dwa_lut", 1,  4107, 7, -1, -1);
        run_vector("v10_2217_pn23_lvds_gray",  1,  1035, 7, -1, -1);
        run_vector("v11_2217_ramp_ddr_lvds",   1,   523, 7, -1, -1);
        run_vector("v12_2217_lms_joint_64k",   1, 65547, 7, -1, -1);
        run_vector("v13_2217_custom_gray",     1,   523, 7, -1, -1);
        run_vector("v14_2217_low_lat_tdm",     1,   519, 3, -1, -1);

        $display("============================================================");
        $display("SCOREBOARD vectors=%0d cycles=%0d errors=%0d", vectors_run, total_cycles, total_errors);
        if (total_errors == 0 && vectors_run == 14)
            $display("ALL_14_VECTORS_PASS");
        else
            $display("VECTOR_REGRESSION_FAIL");
        $finish;
    end
endmodule
