// ============================================================================
// B8: Deterministic Power Mode, Wakeup Timer, DCS Lock & HRG_WA Gyro TDM FSM
//     States: 0=ST_SLEEP, 1=ST_NAP, 2=ST_WAKE, 3=ST_ACTIVE
//     GyroWin mode enters bandgap-preserving fast Nap keeping DCS locked and
//     pulses pipe_clr upon sensing window re-entry to eliminate memory leak.
// ============================================================================
module adc_pwr_clk_ctrl_fsm #(
    parameter integer WAKE_SLEEP_CLKS = 100000,
    parameter integer WAKE_NAP_CLKS   = 100,
    parameter integer WAKE_GYRO_CLKS  = 4,
    parameter integer DCS_LOCK_CLKS   = 100
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       sw_rst,
    input  wire       shdn,
    input  wire       oe,
    input  wire [1:0] pwroff,
    input  wire       gyro_win_mode,
    input  wire       win_gate_in,
    input  wire       dcs_en,
    input  wire       outoff,
    output wire       ana_bg_en,
    output wire       ana_core_en,
    output wire       ana_dcs_en,
    output wire       pad_oen,
    output wire       data_valid,
    output wire       dcs_locked,
    output wire [1:0] fsm_state,
    output wire       pipe_clr
);
    localparam [1:0] ST_SLEEP  = 2'd0;
    localparam [1:0] ST_NAP    = 2'd1;
    localparam [1:0] ST_WAKE   = 2'd2;
    localparam [1:0] ST_ACTIVE = 2'd3;

    reg [1:0]  state;
    reg [17:0] wake_cnt;
    reg [7:0]  dcs_cnt;
    reg        dcs_locked_r;
    reg        pipe_clr_r;
    reg        gyro_nap_r;

    wire req_sleep = (shdn && oe) || (pwroff == 2'b11);
    wire req_gyro  = gyro_win_mode && win_gate_in;
    wire req_nap   = (shdn && !oe) || (pwroff == 2'b10) || req_gyro;
    wire dcs_done  = !dcs_en || (DCS_LOCK_CLKS == 0) ||
                     dcs_locked_r || (dcs_cnt >= (DCS_LOCK_CLKS - 1));

    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= ST_WAKE;
            wake_cnt     <= WAKE_SLEEP_CLKS[17:0];
            dcs_cnt      <= 8'd0;
            dcs_locked_r <= 1'b0;
            pipe_clr_r   <= 1'b0;
            gyro_nap_r   <= 1'b0;
        end else if (sw_rst) begin
            state        <= ST_WAKE;
            wake_cnt     <= WAKE_NAP_CLKS[17:0];
            dcs_cnt      <= 8'd0;
            dcs_locked_r <= 1'b0;
            pipe_clr_r   <= 1'b1;
            gyro_nap_r   <= 1'b0;
        end else begin
            pipe_clr_r <= 1'b0;
            if (req_sleep) begin
                state        <= ST_SLEEP;
                wake_cnt     <= 18'd0;
                dcs_cnt      <= 8'd0;
                dcs_locked_r <= 1'b0;
                gyro_nap_r   <= 1'b0;
            end else if (req_nap) begin
                state    <= ST_NAP;
                wake_cnt <= 18'd0;
                if (req_gyro && !(shdn && !oe) && (pwroff != 2'b10)) begin
                    gyro_nap_r <= 1'b1;
                end else begin
                    gyro_nap_r   <= 1'b0;
                    dcs_cnt      <= 8'd0;
                    dcs_locked_r <= 1'b0;
                end
            end else begin
                case (state)
                    ST_SLEEP: begin
                        state        <= ST_WAKE;
                        wake_cnt     <= WAKE_SLEEP_CLKS[17:0];
                        dcs_cnt      <= 8'd0;
                        dcs_locked_r <= 1'b0;
                        gyro_nap_r   <= 1'b0;
                    end
                    ST_NAP: begin
                        state <= ST_WAKE;
                        if (gyro_nap_r) begin
                            wake_cnt <= WAKE_GYRO_CLKS[17:0];
                        end else begin
                            wake_cnt     <= WAKE_NAP_CLKS[17:0];
                            dcs_cnt      <= 8'd0;
                            dcs_locked_r <= 1'b0;
                        end
                        gyro_nap_r <= 1'b0;
                    end
                    ST_WAKE: begin
                        if (wake_cnt <= 18'd1 && dcs_done) begin
                            state      <= ST_ACTIVE;
                            wake_cnt   <= 18'd0;
                            pipe_clr_r <= 1'b1;
                            if (dcs_en) begin
                                dcs_locked_r <= 1'b1;
                                dcs_cnt      <= DCS_LOCK_CLKS[7:0];
                            end else begin
                                dcs_locked_r <= 1'b0;
                                dcs_cnt      <= 8'd0;
                            end
                        end else begin
                            if (wake_cnt > 18'd0)
                                wake_cnt <= wake_cnt - 18'd1;
                            if (dcs_en) begin
                                if (dcs_cnt < DCS_LOCK_CLKS[7:0])
                                    dcs_cnt <= dcs_cnt + 8'd1;
                            end else begin
                                dcs_cnt      <= 8'd0;
                                dcs_locked_r <= 1'b0;
                            end
                        end
                    end
                    ST_ACTIVE: begin
                        if (dcs_en) begin
                            if (!dcs_locked_r) begin
                                if (dcs_cnt >= (DCS_LOCK_CLKS - 1)) begin
                                    dcs_locked_r <= 1'b1;
                                    dcs_cnt      <= DCS_LOCK_CLKS[7:0];
                                end else begin
                                    dcs_cnt <= dcs_cnt + 8'd1;
                                end
                            end
                        end else begin
                            dcs_cnt      <= 8'd0;
                            dcs_locked_r <= 1'b0;
                        end
                    end
                    default: begin
                        state        <= ST_WAKE;
                        wake_cnt     <= WAKE_SLEEP_CLKS[17:0];
                        dcs_cnt      <= 8'd0;
                        dcs_locked_r <= 1'b0;
                        gyro_nap_r   <= 1'b0;
                    end
                endcase
            end
        end
    end

    assign ana_bg_en   = (state != ST_SLEEP);
    assign ana_core_en = (state == ST_WAKE) || (state == ST_ACTIVE);
    assign ana_dcs_en  = dcs_en && ((state == ST_WAKE) || (state == ST_ACTIVE) || gyro_nap_r);
    assign pad_oen     = (state == ST_ACTIVE) && !oe && !outoff;
    assign data_valid  = (state == ST_ACTIVE) && !pipe_clr_r;
    assign dcs_locked  = dcs_locked_r;
    assign fsm_state   = state;
    assign pipe_clr    = pipe_clr_r;
endmodule
