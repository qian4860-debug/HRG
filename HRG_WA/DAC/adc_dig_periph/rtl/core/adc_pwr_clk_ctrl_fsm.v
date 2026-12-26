// B8: Sleep/Nap/Wake/Active, DCS lock counter, Gyro window and pipeline clear.
module adc_pwr_clk_ctrl_fsm #(
    parameter integer WAKE_SLEEP_CLKS = 100000,
    parameter integer WAKE_NAP_CLKS   = 100,
    parameter integer DCS_LOCK_CLKS   = 100
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        shdn,
    input  wire        oe,
    input  wire [1:0]  pwroff,
    input  wire        gyro_win_mode,
    input  wire        win_gate_in,
    input  wire        dcs_en,
    input  wire        outoff,
    output wire        ana_bg_en,
    output wire        ana_core_en,
    output wire        ana_dcs_en,
    output wire        pad_oen,
    output wire        data_valid,
    output wire        dcs_locked,
    output wire [1:0]  fsm_state,
    output wire        pipe_clr
);
    localparam ST_SLEEP=2'd0, ST_NAP=2'd1, ST_WAKE=2'd2, ST_ACTIVE=2'd3;
    reg [1:0] state;
    reg [31:0] wake_cnt;
    reg [31:0] dcs_cnt;
    reg dcs_locked_r;
    reg pipe_clr_r;
    wire req_sleep = (shdn && oe) || (pwroff == 2'b11);
    wire req_nap = (shdn && !oe) || (pwroff == 2'b10) ||
                   (gyro_win_mode && win_gate_in);
    wire dcs_done = !dcs_en || (DCS_LOCK_CLKS == 0) ||
                    (dcs_cnt >= DCS_LOCK_CLKS - 1);
    always @(posedge clk) begin
        if (!rst_n) begin
            state <= ST_WAKE;
            wake_cnt <= WAKE_SLEEP_CLKS;
            dcs_cnt <= 32'd0;
            dcs_locked_r <= 1'b0;
            pipe_clr_r <= 1'b0;
        end else begin
            pipe_clr_r <= 1'b0;
            if (req_sleep) begin
                state <= ST_SLEEP;
                wake_cnt <= 32'd0;
                dcs_cnt <= 32'd0;
                dcs_locked_r <= 1'b0;
            end else if (req_nap) begin
                state <= ST_NAP;
                wake_cnt <= 32'd0;
                dcs_cnt <= 32'd0;
                dcs_locked_r <= 1'b0;
            end else begin
                case (state)
                    ST_SLEEP: begin
                        state <= ST_WAKE;
                        wake_cnt <= WAKE_SLEEP_CLKS;
                        dcs_cnt <= 32'd0;
                        dcs_locked_r <= 1'b0;
                    end
                    ST_NAP: begin
                        state <= ST_WAKE;
                        wake_cnt <= WAKE_NAP_CLKS;
                        dcs_cnt <= 32'd0;
                        dcs_locked_r <= 1'b0;
                    end
                    ST_WAKE: begin
                        if (wake_cnt <= 32'd1 && dcs_done) begin
                            state <= ST_ACTIVE;
                            wake_cnt <= 32'd0;
                            pipe_clr_r <= 1'b1;
                            if (dcs_en) begin
                                dcs_locked_r <= 1'b1;
                                dcs_cnt <= DCS_LOCK_CLKS;
                            end else begin
                                dcs_locked_r <= 1'b0;
                                dcs_cnt <= 32'd0;
                            end
                        end else begin
                            if (wake_cnt > 32'd0)
                                wake_cnt <= wake_cnt - 32'd1;
                            if (dcs_en) begin
                                if (dcs_cnt < DCS_LOCK_CLKS)
                                    dcs_cnt <= dcs_cnt + 32'd1;
                            end else begin
                                dcs_cnt <= 32'd0;
                                dcs_locked_r <= 1'b0;
                            end
                        end
                    end
                    ST_ACTIVE: begin
                        if (dcs_en) begin
                            if (!dcs_locked_r) begin
                                if (dcs_cnt >= DCS_LOCK_CLKS - 1) begin
                                    dcs_locked_r <= 1'b1;
                                    dcs_cnt <= DCS_LOCK_CLKS;
                                end else begin
                                    dcs_cnt <= dcs_cnt + 32'd1;
                                end
                            end
                        end else begin
                            dcs_cnt <= 32'd0;
                            dcs_locked_r <= 1'b0;
                        end
                    end
                    default: begin
                        state <= ST_WAKE;
                        wake_cnt <= WAKE_SLEEP_CLKS;
                        dcs_cnt <= 32'd0;
                        dcs_locked_r <= 1'b0;
                    end
                endcase
            end
        end
    end
    assign ana_bg_en = (state != ST_SLEEP);
    assign ana_core_en = (state == ST_WAKE) || (state == ST_ACTIVE);
    assign ana_dcs_en = dcs_en && ((state == ST_WAKE) || (state == ST_ACTIVE));
    assign pad_oen = (state == ST_ACTIVE) && !oe && !outoff;
    assign data_valid = (state == ST_ACTIVE) && !pipe_clr_r;
    assign dcs_locked = dcs_locked_r;
    assign fsm_state = state;
    assign pipe_clr = pipe_clr_r;
endmodule
