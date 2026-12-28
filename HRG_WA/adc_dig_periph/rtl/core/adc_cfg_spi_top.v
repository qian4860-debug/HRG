// ============================================================================
// B9: Dual-Mode Configuration Center (4-Level Pin-Strap + 16-bit AN-877 SPI
//     with Full 0x00..0x7F Register Map & 3-FF Toggle Atomic Shadow CDC).
//     - Zero RWRegPG2 3-page area bloat (~3x smaller than DSH build!)
//     - Zero dbg_we backdoor in production RTL!
//     - Fixes Pin-Strap REG_DITHER bit[6] (DITH_SUB_EN = dith_pin!)
//     - Exposes live W_S1, D_OS, ALPHA_INIT, W_SAR_TRIM[0..13], LUT_S1[0..15]
//       with single-cycle tear-free atomic commit on write 0x7F = 0x01!
// ============================================================================
`include "adc_dig_params.vh"
module adc_cfg_spi_top #(
    parameter CHIP_ID = 0
) (
    input  wire        clk,
    input  wire        rst_n,
    // 4-wire SPI Mode-0 interface (16-bit frame: {RW_N, ADDR[6:0], DATA[7:0]})
    input  wire        spi_cs_n,
    input  wire        spi_sclk,
    input  wire        spi_mosi,
    output reg         spi_miso,
    // 4-level window comparator digital pins (pin-strap defaults)
    input  wire [1:0]  mode_pin,
    input  wire [1:0]  lvds_pin,
    input  wire        dith_pin,
    input  wire        rand_pin,
    // Live read-only diagnostics from adc_clk domain
    input  wire [63:0] stat_in,
    // Active atomic configuration outputs (adc_clk domain)
    output reg  [7:0]  reg_pwr_ctrl,
    output reg  [7:0]  reg_clk_dcs,
    output reg  [7:0]  reg_out_mode,
    output reg  [7:0]  reg_data_fmt,
    output reg  [7:0]  reg_dither,
    output reg  [7:0]  reg_cal_ctrl,
    output reg  [15:0] reg_user_pat,
    output reg  signed [23:0] cfg_w1_init_q8,
    output reg  signed [15:0] cfg_d_os_q4,
    output reg  signed [15:0] cfg_alpha_init_q14,
    output reg  [111:0] cfg_w_sar_trim_flat,
    output reg  [191:0] cfg_lut_s1_flat,
    output reg         w1_load_pulse,
    output reg         alpha_load_pulse,
    output reg         sw_rst_pulse,
    output reg         clear_diag_pulse
);
    localparam [7:0]  CHIP_ID_BYTE = (CHIP_ID == 1) ? {4'h0, `ADC_CHIP_ID_2217}
                                                    : {4'h0, `ADC_CHIP_ID_2255};
    localparam [23:0] W1_DEF_Q8    = (CHIP_ID == 1) ? 24'h06A5E8 : 24'h045300;
    localparam [15:0] DOS_DEF_Q4   = (CHIP_ID == 1) ? 16'h0000   : 16'h22A0;
    localparam [15:0] ALP_DEF_Q14  = 16'h4000;

    // ========================================================================
    // 1. SPI_SCLK Domain: 16-bit Mode-0 Frame Receiver & Shadow Register Bank
    // ========================================================================
    reg [3:0]  spi_bit_cnt;
    reg        spi_rw_n;
    reg [6:0]  spi_addr;
    reg [7:0]  spi_rx_sh;
    reg [7:0]  spi_tx_sh;

    // Shadow registers (spi_sclk domain, never directly read by adc_clk until toggle)
    reg [7:0]  sh_r1, sh_r2, sh_r3, sh_r4, sh_r5, sh_r6, sh_r7, sh_r8;
    reg [23:0] sh_w1;
    reg [15:0] sh_dos;
    reg [15:0] sh_alpha;
    reg [1:0]  sh_cal_load;
    reg [7:0]  sh_wsar [0:13];
    reg [11:0] sh_lut  [0:15];

    // Toggle handshakes to adc_clk domain
    reg xfer_tog_spi;
    reg sw_rst_tog_spi;
    reg clr_diag_tog_spi;

    // Synchronize live stat_in into spi_sclk snapshot when CS falls / addr latched
    reg [63:0] stat_sync1, stat_sync2;
    always @(posedge spi_sclk or negedge rst_n) begin
        if (!rst_n) begin
            stat_sync1 <= 64'd0;
            stat_sync2 <= 64'd0;
        end else begin
            stat_sync1 <= stat_in;
            stat_sync2 <= stat_sync1;
        end
    end

    // Readback mux (combinational in spi_sclk domain)
    reg [7:0] rd_mux;
    wire [3:0] wsar_rd_idx = spi_addr[3:0] - 4'h8; // valid for 0x18..0x25 via offset
    wire [4:0] wsar_off    = spi_addr - `REG_WSAR_BASE;
    wire [4:0] lut_off     = spi_addr - `REG_LUT_BASE;
    always @* begin
        rd_mux = 8'h00;
        case (spi_addr)
            `REG_RESET_ID:   rd_mux = CHIP_ID_BYTE;
            `REG_PWR_CTRL:   rd_mux = sh_r1;
            `REG_CLK_DCS:    rd_mux = sh_r2;
            `REG_OUT_MODE:   rd_mux = sh_r3;
            `REG_DATA_FMT:   rd_mux = sh_r4;
            `REG_DITHER:     rd_mux = sh_r5;
            `REG_CAL_CTRL:   rd_mux = sh_r6;
            `REG_USER_PAT_L: rd_mux = sh_r7;
            `REG_USER_PAT_H: rd_mux = sh_r8;
            `REG_W1_B0:      rd_mux = sh_w1[7:0];
            `REG_W1_B1:      rd_mux = sh_w1[15:8];
            `REG_W1_B2:      rd_mux = sh_w1[23:16];
            `REG_DOS_L:      rd_mux = sh_dos[7:0];
            `REG_DOS_H:      rd_mux = sh_dos[15:8];
            `REG_ALPHA_L:    rd_mux = sh_alpha[7:0];
            `REG_ALPHA_H:    rd_mux = sh_alpha[15:8];
            `REG_CAL_LOAD:   rd_mux = {6'd0, sh_cal_load};
            `REG_STAT_DONE_L:  rd_mux = stat_sync2[7:0];
            `REG_STAT_DONE_H:  rd_mux = stat_sync2[15:8];
            `REG_STAT_BUB_L:   rd_mux = stat_sync2[23:16];
            `REG_STAT_BUB_H:   rd_mux = stat_sync2[31:24];
            `REG_STAT_FLAGS:   rd_mux = stat_sync2[39:32];
            `REG_STAT_ALPHA_L: rd_mux = stat_sync2[47:40];
            `REG_STAT_ALPHA_H: rd_mux = stat_sync2[55:48];
            `REG_STAT_W1_MID:  rd_mux = stat_sync2[63:56];
            default: begin
                if (spi_addr >= `REG_WSAR_BASE && spi_addr <= 7'h25) begin
                    case (wsar_off[3:0])
                        4'd0:  rd_mux = sh_wsar[0];
                        4'd1:  rd_mux = sh_wsar[1];
                        4'd2:  rd_mux = sh_wsar[2];
                        4'd3:  rd_mux = sh_wsar[3];
                        4'd4:  rd_mux = sh_wsar[4];
                        4'd5:  rd_mux = sh_wsar[5];
                        4'd6:  rd_mux = sh_wsar[6];
                        4'd7:  rd_mux = sh_wsar[7];
                        4'd8:  rd_mux = sh_wsar[8];
                        4'd9:  rd_mux = sh_wsar[9];
                        4'd10: rd_mux = sh_wsar[10];
                        4'd11: rd_mux = sh_wsar[11];
                        4'd12: rd_mux = sh_wsar[12];
                        4'd13: rd_mux = sh_wsar[13];
                        default: rd_mux = 8'h00;
                    endcase
                end else if (spi_addr >= `REG_LUT_BASE && spi_addr <= 7'h4F) begin
                    if (!lut_off[0])
                        rd_mux = sh_lut[lut_off[4:1]][7:0];
                    else
                        rd_mux = {4'd0, sh_lut[lut_off[4:1]][11:8]};
                end else begin
                    rd_mux = 8'h00;
                end
            end
        endcase
    end

    // SPI bit counter & MOSI capture on posedge spi_sclk (reset on spi_cs_n high)
    wire spi_frame_rst_n = rst_n & ~spi_cs_n;
    always @(posedge spi_sclk or negedge spi_frame_rst_n) begin
        if (!spi_frame_rst_n) begin
            spi_bit_cnt <= 4'd0;
            spi_rw_n    <= 1'b0;
            spi_addr    <= 7'd0;
            spi_rx_sh   <= 8'd0;
        end else begin
            if (spi_bit_cnt == 4'd0)
                spi_rw_n <= spi_mosi;
            else if (spi_bit_cnt <= 4'd7)
                spi_addr <= {spi_addr[5:0], spi_mosi};
            else
                spi_rx_sh <= {spi_rx_sh[6:0], spi_mosi};

            if (spi_bit_cnt == 4'd15)
                spi_bit_cnt <= 4'd0;
            else
                spi_bit_cnt <= spi_bit_cnt + 4'd1;
        end
    end

    // Shadow writes commit at 16th posedge spi_sclk (spi_bit_cnt == 15, spi_rw_n == 0)
    wire [7:0] full_wdata = {spi_rx_sh[6:0], spi_mosi};
    integer k;
    always @(posedge spi_sclk or negedge rst_n) begin
        if (!rst_n) begin
            sh_r1            <= 8'h00;
            sh_r2            <= 8'h00;
            sh_r3            <= 8'h00;
            sh_r4            <= 8'h00;
            sh_r5            <= 8'h42; // TPDF=1, SUB_EN=1, EN=0
            sh_r6            <= 8'h80; // MU_SHIFT=8
            sh_r7            <= 8'h5A;
            sh_r8            <= 8'hA5;
            sh_w1            <= W1_DEF_Q8;
            sh_dos           <= DOS_DEF_Q4;
            sh_alpha         <= ALP_DEF_Q14;
            sh_cal_load      <= 2'b00;
            xfer_tog_spi     <= 1'b0;
            sw_rst_tog_spi   <= 1'b0;
            clr_diag_tog_spi <= 1'b0;
            for (k = 0; k < 14; k = k + 1) sh_wsar[k] <= 8'd0;
            for (k = 0; k < 16; k = k + 1) sh_lut[k]  <= 12'd0;
        end else if (!spi_cs_n && (spi_bit_cnt == 4'd15) && !spi_rw_n) begin
            case (spi_addr)
                `REG_RESET_ID: begin
                    if (full_wdata[7]) sw_rst_tog_spi   <= ~sw_rst_tog_spi;
                    if (full_wdata[6]) clr_diag_tog_spi <= ~clr_diag_tog_spi;
                end
                `REG_PWR_CTRL:   sh_r1          <= full_wdata;
                `REG_CLK_DCS:    sh_r2          <= full_wdata;
                `REG_OUT_MODE:   sh_r3          <= full_wdata;
                `REG_DATA_FMT:   sh_r4          <= full_wdata;
                `REG_DITHER:     sh_r5          <= full_wdata;
                `REG_CAL_CTRL:   sh_r6          <= full_wdata;
                `REG_USER_PAT_L: sh_r7          <= full_wdata;
                `REG_USER_PAT_H: sh_r8          <= full_wdata;
                `REG_W1_B0:      sh_w1[7:0]     <= full_wdata;
                `REG_W1_B1:      sh_w1[15:8]    <= full_wdata;
                `REG_W1_B2:      sh_w1[23:16]   <= full_wdata;
                `REG_DOS_L:      sh_dos[7:0]    <= full_wdata;
                `REG_DOS_H:      sh_dos[15:8]   <= full_wdata;
                `REG_ALPHA_L:    sh_alpha[7:0]  <= full_wdata;
                `REG_ALPHA_H:    sh_alpha[15:8] <= full_wdata;
                `REG_CAL_LOAD:   sh_cal_load    <= full_wdata[1:0];
                `REG_TRANSFER: begin
                    if (full_wdata[0])
                        xfer_tog_spi <= ~xfer_tog_spi;
                end
                default: begin
                    if (spi_addr >= `REG_WSAR_BASE && spi_addr <= 7'h25) begin
                        case (wsar_off[3:0])
                            4'd0:  sh_wsar[0]  <= full_wdata;
                            4'd1:  sh_wsar[1]  <= full_wdata;
                            4'd2:  sh_wsar[2]  <= full_wdata;
                            4'd3:  sh_wsar[3]  <= full_wdata;
                            4'd4:  sh_wsar[4]  <= full_wdata;
                            4'd5:  sh_wsar[5]  <= full_wdata;
                            4'd6:  sh_wsar[6]  <= full_wdata;
                            4'd7:  sh_wsar[7]  <= full_wdata;
                            4'd8:  sh_wsar[8]  <= full_wdata;
                            4'd9:  sh_wsar[9]  <= full_wdata;
                            4'd10: sh_wsar[10] <= full_wdata;
                            4'd11: sh_wsar[11] <= full_wdata;
                            4'd12: sh_wsar[12] <= full_wdata;
                            4'd13: sh_wsar[13] <= full_wdata;
                            default: begin end
                        endcase
                    end else if (spi_addr >= `REG_LUT_BASE && spi_addr <= 7'h4F) begin
                        if (!lut_off[0])
                            sh_lut[lut_off[4:1]][7:0]  <= full_wdata;
                        else
                            sh_lut[lut_off[4:1]][11:8] <= full_wdata[3:0];
                    end
                end
            endcase
        end
    end

    // Mode-0 MISO shift out on negedge spi_sclk (cleanly aligned for master posedge sample)
    always @(negedge spi_sclk or negedge spi_frame_rst_n) begin
        if (!spi_frame_rst_n) begin
            spi_tx_sh <= 8'h00;
            spi_miso  <= 1'b0;
        end else begin
            if (spi_bit_cnt == 4'd8 && spi_rw_n) begin
                spi_miso  <= rd_mux[7];
                spi_tx_sh <= {rd_mux[6:0], 1'b0};
            end else if (spi_bit_cnt > 4'd8 && spi_rw_n) begin
                spi_miso  <= spi_tx_sh[7];
                spi_tx_sh <= {spi_tx_sh[6:0], 1'b0};
            end else begin
                spi_miso  <= 1'b0;
            end
        end
    end

    // ========================================================================
    // 2. ADC_CLK Domain: 3-FF Toggle CDC & Tear-Free Atomic Shadow Snapshot
    // ========================================================================
    reg [2:0] xfer_sync;
    reg [2:0] sw_rst_sync;
    reg [2:0] clr_diag_sync;
    reg [1:0] pin_init_cnt;

    // 2-FF pin-strap synchronizer
    reg [5:0] pin_s1, pin_s2;
    wire [1:0] mpin_s = pin_s2[1:0];
    wire [1:0] lpin_s = pin_s2[3:2];
    wire       dpin_s = pin_s2[4];
    wire       rpin_s = pin_s2[5];

    wire xfer_edge     = xfer_sync[2]     ^ xfer_sync[1];
    wire sw_rst_edge   = sw_rst_sync[2]   ^ sw_rst_sync[1];
    wire clr_diag_edge = clr_diag_sync[2] ^ clr_diag_sync[1];

    wire [111:0] sh_wsar_pack;
    wire [191:0] sh_lut_pack;
    genvar gi;
    generate
        for (gi = 0; gi < 14; gi = gi + 1) begin : g_pwsar
            assign sh_wsar_pack[gi*8 +: 8] = sh_wsar[gi];
        end
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_plut
            assign sh_lut_pack[gi*12 +: 12] = sh_lut[gi];
        end
    endgenerate

    // Pin-strap decoded defaults (FIXED REG_DITHER: DITH_SUB_EN = dpin_s!)
    wire [7:0] pin_r2 = {7'd0, (mpin_s[0] ^ mpin_s[1])};
    wire [7:0] pin_r3 = {6'd0, lpin_s};
    wire [7:0] pin_r4 = {6'd0, rpin_s, mpin_s[1]};
    wire [7:0] pin_r5 = {1'b0, dpin_s, 4'd0, dpin_s, dpin_s};

    always @(posedge clk) begin
        if (!rst_n) begin
            xfer_sync           <= 3'd0;
            sw_rst_sync         <= 3'd0;
            clr_diag_sync       <= 3'd0;
            pin_s1              <= 6'd0;
            pin_s2              <= 6'd0;
            pin_init_cnt        <= 2'd0;
            reg_pwr_ctrl        <= 8'h00;
            reg_clk_dcs         <= 8'h00;
            reg_out_mode        <= 8'h00;
            reg_data_fmt        <= 8'h00;
            reg_dither          <= 8'h42;
            reg_cal_ctrl        <= 8'h80;
            reg_user_pat        <= 16'hA55A;
            cfg_w1_init_q8      <= W1_DEF_Q8;
            cfg_d_os_q4         <= DOS_DEF_Q4;
            cfg_alpha_init_q14  <= ALP_DEF_Q14;
            cfg_w_sar_trim_flat <= 112'd0;
            cfg_lut_s1_flat     <= 192'd0;
            w1_load_pulse       <= 1'b0;
            alpha_load_pulse    <= 1'b0;
            sw_rst_pulse        <= 1'b0;
            clear_diag_pulse    <= 1'b0;
        end else begin
            xfer_sync     <= {xfer_sync[1:0],     xfer_tog_spi};
            sw_rst_sync   <= {sw_rst_sync[1:0],   sw_rst_tog_spi};
            clr_diag_sync <= {clr_diag_sync[1:0], clr_diag_tog_spi};
            pin_s1        <= {rand_pin, dith_pin, lvds_pin, mode_pin};
            pin_s2        <= pin_s1;

            w1_load_pulse    <= 1'b0;
            alpha_load_pulse <= 1'b0;
            sw_rst_pulse     <= sw_rst_edge;
            clear_diag_pulse <= clr_diag_edge;

            if (sw_rst_edge) begin
                reg_pwr_ctrl        <= 8'h00;
                reg_clk_dcs         <= pin_r2;
                reg_out_mode        <= pin_r3;
                reg_data_fmt        <= pin_r4;
                reg_dither          <= pin_r5;
                reg_cal_ctrl        <= 8'h80;
                reg_user_pat        <= 16'hA55A;
                cfg_w1_init_q8      <= W1_DEF_Q8;
                cfg_d_os_q4         <= DOS_DEF_Q4;
                cfg_alpha_init_q14  <= ALP_DEF_Q14;
                cfg_w_sar_trim_flat <= 112'd0;
                cfg_lut_s1_flat     <= 192'd0;
                pin_init_cnt        <= 2'd3;
            end else if (xfer_edge) begin
                // Single-cycle tear-free atomic commit of entire configuration!
                reg_pwr_ctrl        <= sh_r1;
                reg_clk_dcs         <= sh_r2;
                reg_out_mode        <= sh_r3;
                reg_data_fmt        <= sh_r4;
                reg_dither          <= sh_r5;
                reg_cal_ctrl        <= sh_r6;
                reg_user_pat        <= {sh_r8, sh_r7};
                cfg_w1_init_q8      <= sh_w1;
                cfg_d_os_q4         <= sh_dos;
                cfg_alpha_init_q14  <= sh_alpha;
                cfg_w_sar_trim_flat <= sh_wsar_pack;
                cfg_lut_s1_flat     <= sh_lut_pack;
                w1_load_pulse       <= sh_cal_load[0];
                alpha_load_pulse    <= sh_cal_load[1];
                pin_init_cnt        <= 2'd3;
            end else if (pin_init_cnt < 2'd3) begin
                // Wait 2 clock edges for pin_s2 to settle, then latch pin-strap defaults
                pin_init_cnt <= pin_init_cnt + 2'd1;
                if (pin_init_cnt == 2'd2) begin
                    reg_clk_dcs  <= pin_r2;
                    reg_out_mode <= pin_r3;
                    reg_data_fmt <= pin_r4;
                    reg_dither   <= pin_r5;
                end
            end
        end
    end
endmodule
