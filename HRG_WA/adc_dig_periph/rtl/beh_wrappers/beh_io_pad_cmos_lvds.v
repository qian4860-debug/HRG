// ============================================================================
// Behavioral (Non-Synthesizable) Physical IO Pad Wrapper (CMOS 43R & LVDS)
//   Models external CLKOUTA/CLKOUTB clock forwarding (ODDR/MUX at pad ring),
//   Hi-Z tri-state outputs, and 1.75 mA / 3.5 mA LVDS differential swing.
// ============================================================================
`timescale 1ns/1ps
module beh_io_pad_cmos_lvds #(
    parameter integer N_OUT = 16
) (
    input  wire             clk_core,
    input  wire [N_OUT-1:0] da_in,
    input  wire [N_OUT-1:0] db_in,
    input  wire             da_of_in,
    input  wire             db_of_in,
    input  wire             da_oen,
    input  wire             db_oen,
    input  wire             clkout_div2,
    input  wire             clkout_is_demux,
    input  wire             clkout_pol,
    input  wire             clkout_quad_en,
    input  wire [3:0]       dco_dly,
    input  wire             lvds_mode_en,
    input  wire [2:0]       lvds_curr_sel,
    input  wire             lvds_term_on,
    output wire [N_OUT-1:0] pad_da,
    output wire [N_OUT-1:0] pad_db,
    output wire             pad_ofa,
    output wire             pad_ofb,
    output wire             pad_clkouta,
    output wire             pad_clkoutb,
    output real             lvds_vswing_mv
);
    assign pad_da  = da_oen ? da_in    : {N_OUT{1'bz}};
    assign pad_db  = db_oen ? db_in    : {N_OUT{1'bz}};
    assign pad_ofa = da_oen ? da_of_in : 1'bz;
    assign pad_ofb = db_oen ? db_of_in : 1'bz;

    wire clk_sel = clkout_is_demux ? clkout_div2 : clk_core;
    wire clk_pol = clk_sel ^ clkout_pol;
    reg  clk_dly;
    always @* begin
        clk_dly <= #(0.1 * dco_dly + (clkout_quad_en ? 2.0 : 0.0)) clk_pol;
    end

    assign pad_clkouta = da_oen ?  clk_dly : 1'bz;
    assign pad_clkoutb = da_oen ? ~clk_dly : 1'bz;

    always @* begin
        if (!lvds_mode_en || !da_oen)
            lvds_vswing_mv = 0.0;
        else if (lvds_curr_sel == 3'd1)
            lvds_vswing_mv = lvds_term_on ? 175.0 : 350.0; // 1.75 mA into 100R
        else
            lvds_vswing_mv = lvds_term_on ? 350.0 : 700.0; // 3.50 mA into 100R
    end
endmodule
