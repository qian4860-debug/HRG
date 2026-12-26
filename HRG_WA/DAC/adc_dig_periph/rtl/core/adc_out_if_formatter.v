// B7: full-rate CMOS, 1:2 Demux CMOS, LVDS/DDR digital formatting.
module adc_out_if_formatter #(
    parameter N_OUT = 16
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clear,
    input  wire               in_valid,
    input  wire [N_OUT-1:0]   in_data,
    input  wire               in_of,
    input  wire [1:0]         cfg_outmode,
    input  wire               cfg_outoff,
    input  wire               cfg_termon,
    input  wire [2:0]         cfg_ilvds,
    input  wire               cfg_ddr_en,
    input  wire               cfg_clkinv,
    input  wire [1:0]         cfg_clkphase,
    input  wire [3:0]         cfg_dco_dly,
    input  wire               pad_oen,
    output reg                out_valid,
    output reg  [N_OUT-1:0]   out_data,
    output reg                out_of,
    output reg  [N_OUT-1:0]   da_data,
    output reg  [N_OUT-1:0]   db_data,
    output reg                da_of,
    output reg                db_of,
    output wire               da_oen,
    output wire               db_oen,
    output wire               clkouta,
    output wire               clkoutb,
    output wire               lvds_mode_en,
    output wire [2:0]         lvds_curr_sel,
    output wire               lvds_term_on,
    output wire               ddr_lvds_mode
);
    reg phase;
    reg half_tog;
    wire demux = (cfg_outmode == 2'd1) || (cfg_ddr_en && cfg_outmode >= 2'd2);
    always @(posedge clk) begin
        if (!rst_n) begin
            phase <= 1'b0; half_tog <= 1'b0; out_valid <= 1'b0;
            out_data <= {N_OUT{1'b0}}; out_of <= 1'b0;
            da_data <= {N_OUT{1'b0}}; db_data <= {N_OUT{1'b0}};
            da_of <= 1'b0; db_of <= 1'b0;
        end else if (clear) begin
            phase <= 1'b0; half_tog <= 1'b0; out_valid <= 1'b0;
            da_data <= {N_OUT{1'b0}}; db_data <= {N_OUT{1'b0}};
            da_of <= 1'b0; db_of <= 1'b0;
        end else begin
            out_valid <= in_valid;
            if (in_valid) begin
                out_data <= in_data;
                out_of <= in_of;
                if (demux) begin
                    if (!phase) begin
                        da_data <= in_data;
                        da_of <= in_of;
                    end else begin
                        db_data <= in_data;
                        db_of <= in_of;
                    end
                    phase <= ~phase;
                    half_tog <= ~half_tog;
                end else begin
                    da_data <= in_data;
                    da_of <= in_of;
                end
            end
        end
    end
    assign da_oen = pad_oen & ~cfg_outoff & (demux ? 1'b1 : 1'b1);
    assign db_oen = pad_oen & ~cfg_outoff & demux;
    assign lvds_mode_en = (cfg_outmode >= 2'd2);
    assign ddr_lvds_mode = cfg_ddr_en && (cfg_outmode >= 2'd2);
    assign lvds_curr_sel = (cfg_outmode >= 2'd2) ?
        ((cfg_ilvds != 3'd0) ? cfg_ilvds : ((cfg_outmode == 2'd2) ? 3'd1 : 3'd2)) : 3'd0;
    assign lvds_term_on = cfg_termon;
    wire base_clk = demux ? half_tog : clk;
    assign clkouta = base_clk ^ cfg_clkinv ^ cfg_clkphase[1];
    assign clkoutb = ~clkouta;
endmodule
