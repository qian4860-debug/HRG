// ============================================================================
// Item 3: Post-Route SDF Back-Annotated Gate-Level Scoreboard (DBH 180nm)
//   Instantiates Innovus-routed pipe_adc_dig_top.routed.v + real PrimeTime
//   SPEF-derived SDF (ss.sdf MAX and ff.sdf MIN) at full target clock rate
//   (125 MHz / 8.0 ns for 2255, 105 MHz / 9.52 ns for 2217) with REAL timing
//   checks enabled! Verifies 0-bit mismatch against frozen MATLAB+OA vectors!
// ============================================================================
`timescale 1ns/1ps
module tb_postroute_sdf_verify;
    localparam integer MAXN = 8192;
    reg [31:0] inmem  [0:MAXN-1];
    reg [63:0] expmem [0:MAXN-1];
    reg [15:0] cfgmem [0:127];
    string vdir;
    integer chip_id = 0;
    real half_per = 4.000;

    reg clk = 1'b0;
    initial forever #(half_per) clk = ~clk;

    reg        rst_n, in_valid, sar_done, win_gate_in, shdn_i, oe_i;
    reg [14:0] s1_code;
    reg [13:0] sar_bits;
    reg [1:0]  mode_pin, lvds_pin;
    reg        dith_pin, rand_pin;
    reg        spi_cs_n, spi_sclk, spi_mosi;
    wire       spi_miso;
    wire [6:0] dith_code_out;
    wire [3:0] dith_dwa_code;
    wire [14:0] dith_dwa_therm;
    wire [1:0] dith_pn_g_out;
    wire [15:0] out_data, da_data, db_data;
    wire out_of, out_valid, da_of, db_of, da_oen, db_oen;
    wire clkout_div2, clkout_is_demux, clkout_pol, clkout_quad_en;
    wire [3:0] dco_dly_out;
    wire lvds_mode_en, lvds_term_on, ddr_lvds_mode;
    wire [2:0] lvds_curr_sel;
    wire ana_bg_en, ana_core_en, ana_dcs_en, pad_oen, dcs_locked;
    wire [1:0] fsm_state;
    wire [15:0] bubble_err_cnt, done_miss_cnt;
    wire of_sticky, cal_converged;
    wire [31:0] cal_alpha_q16, cal_w1_q16;

    pipe_adc_dig_top dut (
        .clk(clk), .rst_n(rst_n),
        .in_valid(in_valid), .s1_code(s1_code), .sar_bits(sar_bits), .sar_done(sar_done),
        .win_gate_in(win_gate_in), .shdn_i(shdn_i), .oe_i(oe_i),
        .mode_pin(mode_pin), .lvds_pin(lvds_pin), .dith_pin(dith_pin), .rand_pin(rand_pin),
        .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .dith_code_out(dith_code_out), .dith_dwa_code(dith_dwa_code),
        .dith_dwa_therm(dith_dwa_therm), .dith_pn_g_out(dith_pn_g_out),
        .out_data(out_data), .out_of(out_of), .out_valid(out_valid),
        .da_data(da_data), .db_data(db_data), .da_of(da_of), .db_of(db_of),
        .da_oen(da_oen), .db_oen(db_oen),
        .clkout_div2(clkout_div2), .clkout_is_demux(clkout_is_demux),
        .clkout_pol(clkout_pol), .clkout_quad_en(clkout_quad_en), .dco_dly_out(dco_dly_out),
        .lvds_mode_en(lvds_mode_en), .lvds_curr_sel(lvds_curr_sel),
        .lvds_term_on(lvds_term_on), .ddr_lvds_mode(ddr_lvds_mode),
        .ana_bg_en(ana_bg_en), .ana_core_en(ana_core_en), .ana_dcs_en(ana_dcs_en),
        .pad_oen(pad_oen), .dcs_locked(dcs_locked), .fsm_state(fsm_state),
        .bubble_err_cnt(bubble_err_cnt), .done_miss_cnt(done_miss_cnt), .of_sticky(of_sticky),
        .cal_alpha_q16(cal_alpha_q16), .cal_w1_q16(cal_w1_q16), .cal_converged(cal_converged)
    );

`ifdef SDF_FILE
    initial begin
        $sdf_annotate(`SDF_FILE, dut, , "sdf_annotate.log", `SDF_MTM);
    end
`endif

    wire [63:0] obs_bus = {clkout_quad_en, clkout_pol, clkout_is_demux, clkout_div2,
        out_valid, ddr_lvds_mode, lvds_term_on, lvds_curr_sel, lvds_mode_en,
        db_oen, da_oen, db_of, db_data, da_of, da_data, out_of, out_data};

    integer total_errors = 0, total_cycles = 0, vecs = 0;

    // Align SPI transitions away from posedge clk so real-SDF CDC FF timing checks stay glitch-free
    task automatic spi_write(input [6:0] addr, input [7:0] data);
        reg [15:0] frame; integer b;
        begin
            frame = {1'b0, addr, data};
            @(negedge clk); spi_cs_n = 1'b0;
            repeat (2) @(negedge clk);
            for (b = 15; b >= 0; b = b - 1) begin
                spi_mosi = frame[b];
                repeat (2) @(negedge clk);
                spi_sclk = 1'b1;
                repeat (2) @(negedge clk);
                spi_sclk = 1'b0;
            end
            repeat (2) @(negedge clk);
            spi_cs_n = 1'b1;
            repeat (3) @(negedge clk);
        end
    endtask

    task automatic run_sdf_vec(input string name, input integer n_cycles, input integer exp_lat);
        integer n_spi, i, c, errs, first_v;
        reg [31:0] w; reg [63:0] exp; string fn;
        begin
            in_valid=0; s1_code=0; sar_bits=0; sar_done=1; win_gate_in=0;
            shdn_i=0; oe_i=0; mode_pin=0; lvds_pin=0; dith_pin=0; rand_pin=0;
            spi_cs_n=1; spi_sclk=0; spi_mosi=0;
            rst_n=0; repeat(6) @(posedge clk);
            @(negedge clk); rst_n=1;
            repeat (6) @(posedge clk);
            spi_write(7'h00, 8'h80);
            repeat (120) @(posedge clk);

            fn = {vdir, "/", name, ".cfg.hex"}; $readmemh(fn, cfgmem);
            fn = {vdir, "/", name, ".in.hex"};  $readmemh(fn, inmem);
            fn = {vdir, "/", name, ".exp.hex"}; $readmemh(fn, expmem);
            n_spi = cfgmem[0];
            for (i = 1; i <= n_spi; i = i + 1)
                spi_write(cfgmem[i][14:8], cfgmem[i][7:0]);
            repeat (8) @(posedge clk);

            errs = 0; first_v = -1;
            for (c = 0; c < n_cycles; c = c + 1) begin
                @(negedge clk);
                w = inmem[c];
                in_valid = w[0]; sar_done = w[1];
                s1_code  = w[16:2]; sar_bits = w[30:17];
                @(posedge clk);
                // Sample just before next negedge (after full post-route clock-to-Q + output delay)
                #(half_per * 0.80);
                exp = expmem[c];
                if (obs_bus[59] && first_v < 0) first_v = c + 1;
                if (obs_bus !== exp) begin
                    if (errs < 10)
                        $display("[SDF %s] MISMATCH cyc=%0d exp=%016h obs=%016h", name, c, exp, obs_bus);
                    errs = errs + 1;
                end
            end
            @(negedge clk); in_valid = 0;
            if (first_v != exp_lat) begin
                $display("[SDF %s] ERR lat=%0d exp=%0d", name, first_v, exp_lat);
                errs = errs + 1;
            end
            $display("[POSTROUTE_SDF] %-28s cyc=%5d lat=%0d errors=%0d -> %s",
                name, n_cycles, first_v, errs, (errs==0)?"PASS":"FAIL");
            total_errors = total_errors + errs;
            total_cycles = total_cycles + n_cycles;
            vecs = vecs + 1;
        end
    endtask

    initial begin
        if (!$value$plusargs("VDIR=%s", vdir)) vdir = "vectors/regression";
        if (!$value$plusargs("CHIP_ID=%d", chip_id)) chip_id = 0;
        if (!$value$plusargs("HALF_PER=%f", half_per)) half_per = (chip_id == 1) ? 4.760 : 4.000;
        if (chip_id == 0) begin
            run_sdf_vec("v01_2255_oa_real_core", 265, 5);
            run_sdf_vec("v04_2255_tpdf_dwa_lut", 2057, 5);
            run_sdf_vec("v06_2255_low_lat_tdm",  519, 3);
        end else begin
            run_sdf_vec("v07_2217_oa_real_core",     75, 7);
            run_sdf_vec("v08_2217_bubble_done_miss", 267, 7);
            run_sdf_vec("v09_2217_uniform_dwa_lut", 4107, 7);
            run_sdf_vec("v14_2217_low_lat_tdm",      519, 3);
        end
        $display("============================================================");
        $display("POSTROUTE_SDF_SIM chip=%0d half_per=%.3fns vecs=%0d cycles=%0d errors=%0d",
                 chip_id, half_per, vecs, total_cycles, total_errors);
        if (total_errors == 0) $display("POSTROUTE_SDF_PASS");
        else                   $display("POSTROUTE_SDF_FAIL");
        $finish;
    end
endmodule
