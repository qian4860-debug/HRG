// ============================================================================
// B7: Multi-Mode High-Speed Output Formatter (Full CMOS, 1:2 Demux CMOS TD03,
//     Low-Power / Standard / DDR LVDS).
//     100% CTS-Clean: ZERO combinational logic on primary clock 'clk'
//     (eliminates DC/PT TIM-052 non-unate clock network hazard!).
//     Drives clean registered clkout_div2 + IO clock-pad phase/pol controls.
// ============================================================================
module adc_out_if_formatter #(
    parameter integer N_OUT = 16
) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire             clear,
    input  wire             in_valid,
    input  wire [N_OUT-1:0] in_data,
    input  wire             in_of,
    input  wire [1:0]       cfg_outmode,
    input  wire             cfg_outoff,
    input  wire             cfg_termon,
    input  wire [2:0]       cfg_ilvds,
    input  wire             cfg_ddr_en,
    input  wire             cfg_clkinv,
    input  wire [1:0]       cfg_clkphase,
    input  wire             pad_oen,
    output reg              out_valid,
    output reg  [N_OUT-1:0] out_data,
    output reg              out_of,
    output reg  [N_OUT-1:0] da_data,
    output reg  [N_OUT-1:0] db_data,
    output reg              da_of,
    output reg              db_of,
    output wire             da_oen,
    output wire             db_oen,
    output reg              clkout_div2,
    output wire             clkout_is_demux,
    output wire             clkout_pol,
    output wire             clkout_quad_en,
    output wire             lvds_mode_en,
    output wire [2:0]       lvds_curr_sel,
    output wire             lvds_term_on,
    output wire             ddr_lvds_mode
);
    reg phase;
    wire demux = (cfg_outmode == 2'd1) || (cfg_ddr_en && (cfg_outmode >= 2'd2));

    always @(posedge clk) begin
        if (!rst_n) begin
            phase       <= 1'b0;
            clkout_div2 <= 1'b0;
            out_valid   <= 1'b0;
            out_data    <= {N_OUT{1'b0}};
            out_of      <= 1'b0;
            da_data     <= {N_OUT{1'b0}};
            db_data     <= {N_OUT{1'b0}};
            da_of       <= 1'b0;
            db_of       <= 1'b0;
        end else if (clear) begin
            phase       <= 1'b0;
            clkout_div2 <= 1'b0;
            out_valid   <= 1'b0;
            da_data     <= {N_OUT{1'b0}};
            db_data     <= {N_OUT{1'b0}};
            da_of       <= 1'b0;
            db_of       <= 1'b0;
        end else begin
            out_valid <= in_valid;
            if (in_valid) begin
                out_data <= in_data;
                out_of   <= in_of;
                if (demux) begin
                    if (!phase) begin
                        da_data <= in_data;
                        da_of   <= in_of;
                    end else begin
                        db_data <= in_data;
                        db_of   <= in_of;
                    end
                    phase       <= ~phase;
                    clkout_div2 <= ~clkout_div2;
                end else begin
                    da_data <= in_data;
                    da_of   <= in_of;
                end
            end
        end
    end

    assign da_oen          = pad_oen & ~cfg_outoff;
    assign db_oen          = pad_oen & ~cfg_outoff & demux;
    assign lvds_mode_en    = (cfg_outmode >= 2'd2);
    assign ddr_lvds_mode   = cfg_ddr_en && (cfg_outmode >= 2'd2);
    assign lvds_curr_sel   = (cfg_outmode >= 2'd2) ?
                             ((cfg_ilvds != 3'd0) ? cfg_ilvds :
                              ((cfg_outmode == 2'd2) ? 3'd1 : 3'd2)) : 3'd0;
    assign lvds_term_on    = cfg_termon;
    assign clkout_is_demux = demux;
    assign clkout_pol      = cfg_clkinv ^ cfg_clkphase[1];
    assign clkout_quad_en  = cfg_clkphase[0];
endmodule
