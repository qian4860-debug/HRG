// Directed RTL checks for B8 wake/DCS/gyro timing and B7 output modes.
`timescale 1ns/1ps
module tb_b8_fsm_b7_if;
    reg clk = 0; always #5 clk = ~clk;
    reg rst_n;
    reg shdn, oe, gyro_mode, win_gate, dcs_en, outoff;
    reg [1:0] pwroff;
    wire bg, core, dcs, pad, dv, locked, pipe_clr;
    wire [1:0] state;
    adc_pwr_clk_ctrl_fsm #(.WAKE_SLEEP_CLKS(12), .WAKE_NAP_CLKS(4), .DCS_LOCK_CLKS(3)) u_b8 (
        .clk(clk), .rst_n(rst_n), .shdn(shdn), .oe(oe), .pwroff(pwroff),
        .gyro_win_mode(gyro_mode), .win_gate_in(win_gate), .dcs_en(dcs_en),
        .outoff(outoff), .ana_bg_en(bg), .ana_core_en(core), .ana_dcs_en(dcs),
        .pad_oen(pad), .data_valid(dv), .dcs_locked(locked),
        .fsm_state(state), .pipe_clr(pipe_clr));

    // B7
    reg b7_rst, b7_clr, b7_valid, b7_of;
    reg [15:0] b7_data;
    reg [1:0] b7_outmode, b7_clkphase;
    reg b7_outoff, b7_termon, b7_ddr, b7_clkinv, b7_pad_oen;
    reg [2:0] b7_ilvds;
    reg [3:0] b7_dco;
    wire b7_ov, b7_oo, b7_dao, b7_dbo, b7_daoe, b7_dboe;
    wire [15:0] b7_od, b7_da, b7_db;
    wire b7_clka, b7_clkb, b7_lvds, b7_term, b7_ddr_o;
    wire [2:0] b7_curr;
    adc_out_if_formatter #(.N_OUT(16)) u_b7 (
        .clk(clk), .rst_n(b7_rst), .clear(b7_clr), .in_valid(b7_valid),
        .in_data(b7_data), .in_of(b7_of), .cfg_outmode(b7_outmode),
        .cfg_outoff(b7_outoff), .cfg_termon(b7_termon), .cfg_ilvds(b7_ilvds),
        .cfg_ddr_en(b7_ddr), .cfg_clkinv(b7_clkinv),
        .cfg_clkphase(b7_clkphase), .cfg_dco_dly(b7_dco), .pad_oen(b7_pad_oen),
        .out_valid(b7_ov), .out_data(b7_od), .out_of(b7_oo),
        .da_data(b7_da), .db_data(b7_db), .da_of(b7_dao), .db_of(b7_dbo),
        .da_oen(b7_daoe), .db_oen(b7_dboe), .clkouta(b7_clka),
        .clkoutb(b7_clkb), .lvds_mode_en(b7_lvds), .lvds_curr_sel(b7_curr),
        .lvds_term_on(b7_term), .ddr_lvds_mode(b7_ddr_o));

    integer i, errs, wc, sleep_seen;
    task automatic tick; begin @(posedge clk); #1; end endtask
    task automatic neg; begin @(negedge clk); end endtask
    initial begin
        errs=0; rst_n=1; shdn=0; oe=0; gyro_mode=0; win_gate=0; dcs_en=1;
        outoff=0; pwroff=0; b7_rst=0; b7_clr=0; b7_valid=0; b7_of=0;
        b7_data=0; b7_outmode=0; b7_clkphase=0; b7_outoff=0; b7_termon=0;
        b7_ddr=0; b7_clkinv=0; b7_pad_oen=1; b7_ilvds=0; b7_dco=0;
        #2; rst_n=0; b7_rst=0; repeat(3) tick();
        if (state !== 2'd2) begin errs=errs+1; $display("[B8] reset not WAKE"); end
        neg(); rst_n=1; b7_rst=1;
        // 12 cycles from reset-held WAKE to ACTIVE.
        for (i=1; i<=12; i=i+1) tick();
        if (state !== 2'd3 || !pipe_clr || dv || !pad || !core || !bg) begin
            errs=errs+1;
            $display("[B8] wake12 failed state=%0d pclr=%b dv=%b pad=%b", state, pipe_clr, dv, pad);
        end
        tick();
        if (pipe_clr || !dv || !dcs || !locked) begin
            errs=errs+1;
            $display("[B8] post-wake valid/DCS failed pclr=%b dv=%b dcs=%b locked=%b", pipe_clr,dv,dcs,locked);
        end
        // OE high -> pads Hi-Z, core/data_valid remains alive.
        neg(); oe=1; tick();
        if (pad || !dv) begin errs=errs+1; $display("[B8] OE Hi-Z failed"); end
        neg(); oe=0;
        // NAP via SHDN high/OE low: only bandgap stays on.
        neg(); shdn=1; tick();
        if (state !== 2'd1 || !bg || core || pad || dv) begin
            errs=errs+1; $display("[B8] NAP failed state=%0d bg=%b core=%b", state,bg,core);
        end
        // release: WAKE lasts exactly 4 clock outputs and pipe_clr pulses.
        neg(); shdn=0; wc=0; sleep_seen=0;
        for (i=1; i<=8; i=i+1) begin
            tick();
            if (state == 2'd2) wc=wc+1;
            if (pipe_clr) sleep_seen=sleep_seen+1;
            if (state == 2'd3) begin
                if (i != 5) begin errs=errs+1; $display("[B8] NAP wake latency %0d",i); end
                i=9;
            end
        end
        if (wc != 4 || sleep_seen != 1 || state != 3 || dv) begin
            errs=errs+1;
            $display("[B8] NAP wake count=%0d pulse=%0d state=%0d",wc,sleep_seen,state);
        end
        tick();
        if (!dv || pipe_clr) begin errs=errs+1; $display("[B8] post-NAP valid failed"); end
        // Toggle DCS off then on in ACTIVE: lock after three clocks.
        neg(); dcs_en=0; tick();
        if (locked) begin errs=errs+1; $display("[B8] DCS did not clear"); end
        neg(); dcs_en=1; wc=0;
        for (i=1; i<=5; i=i+1) begin tick(); if (locked && wc==0) wc=i; end
        if (wc != 3) begin errs=errs+1; $display("[B8] DCS lock at %0d expected3",wc); end
        // Gyro shutter window -> NAP preserving bandgap, then wake+clear.
        neg(); gyro_mode=1; win_gate=1; dcs_en=0; tick();
        if (state !== 2'd1 || !bg || core) begin errs=errs+1; $display("[B8] GYRO nap failed"); end
        neg(); win_gate=0; wc=0; sleep_seen=0;
        for (i=1; i<=8; i=i+1) begin
            tick();
            if (state == 2'd2) wc=wc+1;
            if (pipe_clr) sleep_seen=sleep_seen+1;
            if (state == 2'd3) i=9;
        end
        if (wc != 4 || sleep_seen != 1 || state != 3) begin
            errs=errs+1; $display("[B8] GYRO wake/clear count=%0d pulse=%0d",wc,sleep_seen);
        end
        // SHDN+OE full sleep: all enables off.
        neg(); shdn=1; oe=1; tick();
        if (state !== 0 || bg || core || dcs || pad || dv) begin
            errs=errs+1; $display("[B8] SLEEP failed state=%0d",state);
        end

        // ---------------- B7 full-rate CMOS ----------------
        neg(); b7_clr=1; b7_rst=0; tick(); neg(); b7_clr=0; b7_rst=1;
        b7_outmode=0; b7_pad_oen=1; b7_outoff=0; b7_valid=1; b7_data=16'h1234; b7_of=1;
        tick();
        if (!b7_ov || b7_od!==16'h1234 || b7_oo!==1'b1 ||
            b7_da!==16'h1234 || b7_daoe!==1'b1 || b7_dboe!==1'b0) begin
            errs=errs+1; $display("[B7] full CMOS failed od=%04h oe=%b/%b", b7_od,b7_daoe,b7_dboe);
        end
        // ---------------- B7 1:2 Demux CMOS ----------------
        neg(); b7_clr=1; tick(); neg(); b7_clr=0; b7_outmode=1;
        b7_data=16'hAAAA; b7_of=0; tick();
        if (!b7_ov || b7_da!==16'hAAAA || b7_daoe!==1 || b7_dboe!==1 || b7_lvds!==0) begin
            errs=errs+1; $display("[B7] demux even failed DA=%04h",b7_da);
        end
        neg(); b7_data=16'h5555; b7_of=1; tick();
        if (b7_da!==16'hAAAA || b7_db!==16'h5555 || b7_dbo!==1'b1) begin
            errs=errs+1; $display("[B7] demux odd failed DA=%04h DB=%04h",b7_da,b7_db);
        end
        neg(); b7_data=16'h0F0F; b7_of=0; tick();
        if (b7_da!==16'h0F0F) begin errs=errs+1; $display("[B7] demux second even failed"); end
        // ---------------- LVDS controls ----------------
        neg(); b7_outmode=2; b7_ilvds=0; b7_termon=1; tick();
        if (!b7_lvds || b7_curr!==3'd1 || !b7_term || b7_ddr_o) begin
            errs=errs+1; $display("[B7] LP LVDS controls failed");
        end
        neg(); b7_outmode=3; b7_ilvds=0; tick();
        if (!b7_lvds || b7_curr!==3'd2) begin errs=errs+1; $display("[B7] Std LVDS controls failed"); end
        neg(); b7_ilvds=3; b7_ddr=1; tick();
        if (b7_curr!==3'd3 || !b7_ddr_o) begin errs=errs+1; $display("[B7] DDR LVDS controls failed"); end
        neg(); b7_outoff=1; tick();
        if (b7_daoe!==0 || b7_dboe!==0) begin errs=errs+1; $display("[B7] outoff gating failed"); end
        neg(); b7_valid=0; tick();
        if (b7_ov!==0) begin errs=errs+1; $display("[B7] valid did not deassert"); end

        $display("============================================================");
        $display("B8_B7_DIRECTED errors=%0d", errs);
        if (errs==0) $display("B8_B7_DIRECTED_PASS"); else $display("B8_B7_DIRECTED_FAIL");
        $finish;
    end
endmodule
