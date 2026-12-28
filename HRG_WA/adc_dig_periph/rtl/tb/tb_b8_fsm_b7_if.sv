// ============================================================================
// Directed Scoreboard: B8 Power/DCS/GyroWin FSM + B7 Formatter + IO Pad Wrapper
//                      + 4-Level Window Comparator Behavioral Decoder
// ============================================================================
`timescale 1ns/1ps
module tb_b8_fsm_b7_if;
    reg clk = 0; always #4 clk = ~clk; // 125 MHz
    reg rst_n, sw_rst, shdn, oe, gyro_mode, win_gate, dcs_en, outoff;
    reg [1:0] pwroff;
    wire bg, core, dcs, pad, dv, locked, pipe_clr;
    wire [1:0] state;

    adc_pwr_clk_ctrl_fsm #(
        .WAKE_SLEEP_CLKS(12), .WAKE_NAP_CLKS(4), .WAKE_GYRO_CLKS(2), .DCS_LOCK_CLKS(3)
    ) u_b8 (
        .clk(clk), .rst_n(rst_n), .sw_rst(sw_rst),
        .shdn(shdn), .oe(oe), .pwroff(pwroff),
        .gyro_win_mode(gyro_mode), .win_gate_in(win_gate),
        .dcs_en(dcs_en), .outoff(outoff),
        .ana_bg_en(bg), .ana_core_en(core), .ana_dcs_en(dcs),
        .pad_oen(pad), .data_valid(dv), .dcs_locked(locked),
        .fsm_state(state), .pipe_clr(pipe_clr)
    );

    // B7 + Behavioral Physical IO Pad Macro
    reg b7_rst, b7_clr, b7_v, b7_of;
    reg [15:0] b7_d;
    reg [1:0]  b7_om, b7_ph;
    reg        b7_off, b7_term, b7_ddr, b7_inv, b7_poen;
    reg [2:0]  b7_ilvds;
    wire b7_ov, b7_oo, b7_dao, b7_dbo, b7_daoe, b7_dboe;
    wire [15:0] b7_od, b7_da, b7_db;
    wire b7_div2, b7_demux, b7_pol, b7_quad, b7_lvds, b7_ton, b7_ddro;
    wire [2:0] b7_curr;

    adc_out_if_formatter #(.N_OUT(16)) u_b7 (
        .clk(clk), .rst_n(b7_rst), .clear(b7_clr), .in_valid(b7_v),
        .in_data(b7_d), .in_of(b7_of), .cfg_outmode(b7_om),
        .cfg_outoff(b7_off), .cfg_termon(b7_term), .cfg_ilvds(b7_ilvds),
        .cfg_ddr_en(b7_ddr), .cfg_clkinv(b7_inv), .cfg_clkphase(b7_ph),
        .pad_oen(b7_poen), .out_valid(b7_ov), .out_data(b7_od), .out_of(b7_oo),
        .da_data(b7_da), .db_data(b7_db), .da_of(b7_dao), .db_of(b7_dbo),
        .da_oen(b7_daoe), .db_oen(b7_dboe),
        .clkout_div2(b7_div2), .clkout_is_demux(b7_demux),
        .clkout_pol(b7_pol), .clkout_quad_en(b7_quad),
        .lvds_mode_en(b7_lvds), .lvds_curr_sel(b7_curr),
        .lvds_term_on(b7_ton), .ddr_lvds_mode(b7_ddro)
    );

    wire [15:0] pad_da, pad_db;
    wire pad_ofa, pad_ofb, pad_ca, pad_cb;
    real lvds_mv;
    beh_io_pad_cmos_lvds #(.N_OUT(16)) u_pad (
        .clk_core(clk), .da_in(b7_da), .db_in(b7_db),
        .da_of_in(b7_dao), .db_of_in(b7_dbo), .da_oen(b7_daoe), .db_oen(b7_dboe),
        .clkout_div2(b7_div2), .clkout_is_demux(b7_demux),
        .clkout_pol(b7_pol), .clkout_quad_en(b7_quad), .dco_dly(4'd0),
        .lvds_mode_en(b7_lvds), .lvds_curr_sel(b7_curr), .lvds_term_on(b7_ton),
        .pad_da(pad_da), .pad_db(pad_db), .pad_ofa(pad_ofa), .pad_ofb(pad_ofb),
        .pad_clkouta(pad_ca), .pad_clkoutb(pad_cb), .lvds_vswing_mv(lvds_mv)
    );

    // 4-Level Window Comparator check
    real v_pin_in;
    wire [1:0] pin2b;
    beh_4level_pin_decoder u_pin4 (.v_pin(v_pin_in), .vdd(3.3), .code_2b(pin2b));

    integer i, errs, wc, pseen;
    task automatic tick; begin @(posedge clk); #1; end endtask
    task automatic neg;  begin @(negedge clk); end endtask

    initial begin
        errs=0; rst_n=0; sw_rst=0; shdn=0; oe=0; gyro_mode=0; win_gate=0;
        dcs_en=1; outoff=0; pwroff=0;
        b7_rst=0; b7_clr=0; b7_v=0; b7_of=0; b7_d=0; b7_om=0; b7_ph=0;
        b7_off=0; b7_term=0; b7_ddr=0; b7_inv=0; b7_poen=1; b7_ilvds=0;
        v_pin_in = 0.0;

        // 4-level resistor divider thresholds (0V, 1/3 VDD, 2/3 VDD, VDD)
        #1; if (pin2b !== 2'b00) errs=errs+1;
        v_pin_in = 1.1; #1; if (pin2b !== 2'b01) errs=errs+1;
        v_pin_in = 2.2; #1; if (pin2b !== 2'b10) errs=errs+1;
        v_pin_in = 3.3; #1; if (pin2b !== 2'b11) errs=errs+1;

        // B8 POR Wake (12 cycles -> ACTIVE + pipe_clr)
        repeat(3) tick();
        if (state !== 2'd2) errs=errs+1;
        neg(); rst_n=1; b7_rst=1;
        for (i=1; i<=12; i=i+1) tick();
        if (state!==2'd3 || !pipe_clr || dv || !locked) begin
            errs=errs+1; $display("[B8] POR wake12 fail state=%0d pclr=%b dv=%b lck=%b", state,pipe_clr,dv,locked);
        end
        tick();
        if (!dv || pipe_clr) errs=errs+1;

        // Commercial NAP (SHDN=1, OE=0 -> BG=1, Core=0, DCS unlocked, wake=4)
        neg(); shdn=1; tick();
        if (state!==2'd1 || !bg || core || pad || dv || locked) errs=errs+1;
        neg(); shdn=0; wc=0; pseen=0;
        for (i=1; i<=8; i=i+1) begin
            tick();
            if (state==2'd2) wc=wc+1;
            if (pipe_clr) pseen=pseen+1;
            if (state==2'd3) i=9;
        end
        if (wc!==4 || pseen!==1 || state!==2'd3 || !locked) begin
            errs=errs+1; $display("[B8] NAP wake4 fail wc=%0d pseen=%0d lck=%b", wc,pseen,locked);
        end
        tick();

        // HRG_WA GyroWin TDM Shutter: enters NAP keeping BG=1 AND DCS_LOCKED=1, wakes in 2 cycles!
        neg(); gyro_mode=1; win_gate=1; tick();
        if (state!==2'd1 || !bg || core || !dcs || !locked) begin
            errs=errs+1; $display("[B8] GYRO nap fail state=%0d bg=%b dcs=%b lck=%b", state,bg,dcs,locked);
        end
        neg(); win_gate=0; wc=0; pseen=0;
        for (i=1; i<=6; i=i+1) begin
            tick();
            if (state==2'd2) wc=wc+1;
            if (pipe_clr) pseen=pseen+1;
            if (state==2'd3) i=9;
        end
        if (wc!==2 || pseen!==1 || !locked) begin
            errs=errs+1; $display("[B8] GYRO fast-wake2 fail wc=%0d pseen=%0d lck=%b", wc,pseen,locked);
        end

        // SLEEP (SHDN=1, OE=1 -> all off)
        neg(); shdn=1; oe=1; tick();
        if (state!==2'd0 || bg || core || dcs || pad || dv) errs=errs+1;

        // B7 Full CMOS -> DB must be Hi-Z at Pad!
        neg(); b7_om=0; b7_poen=1; b7_v=1; b7_d=16'h1234; b7_of=1; tick();
        if (pad_da !== 16'h1234 || pad_db !== 16'hzzzz || pad_ca !== ~pad_cb) begin
            errs=errs+1; $display("[B7] Full CMOS pad fail da=%h db=%h", pad_da, pad_db);
        end

        // B7 Demux CMOS -> DA=even, DB=odd, CLKOUT_DIV2 toggles every accepted cycle
        neg(); b7_clr=1; tick(); neg(); b7_clr=0; b7_om=1;
        b7_d=16'hAAAA; b7_of=0; tick();
        if (pad_da !== 16'hAAAA || !b7_demux || b7_div2 !== 1'b1) errs=errs+1;
        neg(); b7_d=16'h5555; b7_of=1; tick();
        if (pad_da !== 16'hAAAA || pad_db !== 16'h5555 || pad_ofb !== 1'b1 || b7_div2 !== 1'b0) errs=errs+1;

        // B7 LP-LVDS (175 mV) & Std-LVDS (350 mV) + 4 CLKPHASE quadrants
        neg(); b7_om=2; b7_term=1; b7_ilvds=0; b7_ph=2'b11; tick();
        if (!b7_lvds || b7_curr !== 3'd1 || !b7_quad || !b7_pol || lvds_mv != 175.0) errs=errs+1;
        neg(); b7_om=3; b7_term=1; b7_ilvds=0; b7_ddr=1; b7_ph=2'b01; tick();
        if (!b7_lvds || b7_curr !== 3'd2 || !b7_ddro || !b7_quad || b7_pol || lvds_mv != 350.0) errs=errs+1;

        $display("============================================================");
        $display("B8_B7_DIRECTED errors=%0d", errs);
        if (errs == 0) $display("B8_B7_DIRECTED_PASS");
        else           $display("B8_B7_DIRECTED_FAIL");
        $finish;
    end
endmodule
