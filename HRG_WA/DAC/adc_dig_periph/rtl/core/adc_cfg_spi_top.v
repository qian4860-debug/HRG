// B9: 4-level pin-strap defaults + 16-bit SPI + atomic shadow transfer.
// 16 clocks carry {RW(read=1), ADDR[6:0], DATA[7:0]}.  The logical 0xFF
// transfer register is mapped to the 7-bit wire alias 0x7F (the only way an
// 8-bit address fits the specified 16-bit frame).
module adc_cfg_spi_top #(
    parameter CHIP_ID = 0
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        spi_cs_n,
    input  wire        spi_sclk,
    input  wire        spi_mosi,
    output wire        spi_miso,
    input  wire [1:0]  mode_pin,
    input  wire [1:0]  lvds_pin,
    input  wire        dith_pin,
    input  wire        rand_pin,
    input  wire        dbg_we,
    input  wire [7:0]  dbg_addr,
    input  wire [7:0]  dbg_wdata,
    input  wire [63:0] stat_in,
    output wire [63:0] cfg_bus
);
    localparam [3:0] CHIP_ID4 = (CHIP_ID == 1) ? 4'h7 : 4'h5;
    reg [7:0] shadow [0:255];
    reg [7:0] snap   [0:255];
    reg [7:0] active [0:255];
    reg [15:0] shreg;
    reg [4:0] bitcnt;
    reg [7:0] miso_r;
    reg req_tog;
    reg ack_tog;
    reg req_sync1, req_sync2;
    reg ack_sync1, ack_sync2;
    reg [63:0] stat_sync1, stat_sync2;
    wire [7:0] hdr_addr = {shreg[5:0], spi_mosi};
    wire hdr_rw = shreg[6];
    wire [15:0] frame = {shreg[14:0], spi_mosi};
    reg [7:0] rd_byte;
    wire [7:0] r1, r2, r3, r4, r5, r6, r7, r8;
    integer i;

    function [7:0] reset_byte;
        input [7:0] addr;
        input [1:0] mpin;
        input [1:0] lpin;
        input dpin;
        input rpin;
        begin
            reset_byte = 8'h00;
            case (addr)
                8'h02: reset_byte = {7'b0, mpin[0] ^ mpin[1]};
                8'h03: reset_byte = {6'b0, lpin};
                8'h04: reset_byte = {6'b0, rpin, mpin[1]};
                8'h05: reset_byte = {6'b0, 1'b1, dpin};
                8'h07: reset_byte = 8'h5A;
                8'h08: reset_byte = 8'hA5;
                default: reset_byte = 8'h00;
            endcase
        end
    endfunction

    // ---------------- SPI sclk domain (async assert reset) ----------------
    always @(posedge spi_sclk or posedge spi_cs_n or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 256; i = i + 1) begin
                shadow[i] <= reset_byte(i[7:0], mode_pin, lvds_pin, dith_pin, rand_pin);
                snap[i] <= reset_byte(i[7:0], mode_pin, lvds_pin, dith_pin, rand_pin);
            end
            shreg <= 16'd0;
            bitcnt <= 5'd0;
            miso_r <= 8'd0;
            req_tog <= 1'b0;
            ack_sync1 <= 1'b0;
            ack_sync2 <= 1'b0;
            stat_sync1 <= 64'd0;
            stat_sync2 <= 64'd0;
        end else if (spi_cs_n) begin
            // Frame boundary: CS rising resets bit count even without an idle
            // SCLK edge (synthesizable async protocol reset).
            shreg <= 16'd0;
            bitcnt <= 5'd0;
            miso_r <= 8'd0;
        end else begin
            ack_sync1 <= ack_tog;
            ack_sync2 <= ack_sync1;
            stat_sync1 <= stat_in;
            stat_sync2 <= stat_sync1;
            if (bitcnt < 5'd16) begin
                shreg <= {shreg[14:0], spi_mosi};
                if (bitcnt == 5'd7 && hdr_rw)
                    miso_r <= rd_byte;
                if (bitcnt == 5'd15 && !frame[15]) begin
                    if (frame[14:8] == 7'h7F) begin
                        if (frame[7:0] == 8'h01 && req_tog == ack_sync2) begin
                            for (i = 0; i < 256; i = i + 1)
                                snap[i] <= shadow[i];
                            req_tog <= ~req_tog;
                        end
                    end else if (frame[14:8] != 7'h00) begin
                        shadow[frame[14:8]] <= frame[7:0];
                    end
                end
                bitcnt <= bitcnt + 5'd1;
            end
        end
    end

    // Read mux is evaluated for the header address.  RO status is a
    // double-flop synchronized view; config reads return the SPI shadow.
    always @* begin
        rd_byte = 8'h00;
        if (hdr_addr == 8'h00)
            rd_byte = {4'h0, CHIP_ID4};
        else if (hdr_addr == 8'hFF)
            rd_byte = 8'h00;
        else if (hdr_addr >= 8'h50 && hdr_addr <= 8'h57) begin
            case (hdr_addr)
                8'h50: rd_byte = stat_sync2[7:0];
                8'h51: rd_byte = stat_sync2[15:8];
                8'h52: rd_byte = stat_sync2[23:16];
                8'h53: rd_byte = stat_sync2[31:24];
                8'h54: rd_byte = stat_sync2[39:32];
                8'h55: rd_byte = stat_sync2[47:40];
                8'h56: rd_byte = stat_sync2[55:48];
                8'h57: rd_byte = stat_sync2[63:56];
                default: rd_byte = 8'h00;
            endcase
        end
        else
            rd_byte = shadow[hdr_addr];
    end
    assign spi_miso = (bitcnt >= 5'd8 && bitcnt < 5'd16) ?
                       miso_r[5'd15 - bitcnt] : 1'b0;

    // ---------------- adc_clk domain: atomic snapshot load ----------------
    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 0; i < 256; i = i + 1)
                active[i] <= reset_byte(i[7:0], mode_pin, lvds_pin, dith_pin, rand_pin);
            req_sync1 <= 1'b0;
            req_sync2 <= 1'b0;
            ack_tog <= 1'b0;
        end else begin
            req_sync1 <= req_tog;
            req_sync2 <= req_sync1;
            if (req_sync2 != ack_tog) begin
                for (i = 0; i < 256; i = i + 1)
                    active[i] <= snap[i];
                ack_tog <= req_sync2;
            end
            if (dbg_we && dbg_addr != 8'hFF)
                active[dbg_addr] <= dbg_wdata;
        end
    end
    assign r1 = active[8'h01];
    assign r2 = active[8'h02];
    assign r3 = active[8'h03];
    assign r4 = active[8'h04];
    assign r5 = active[8'h05];
    assign r6 = active[8'h06];
    assign r7 = active[8'h07];
    assign r8 = active[8'h08];
    // DITHER byte bit3 is reserved; pack {sub,amp[1:0],dwa,tpdf,en} contiguously.
    wire [5:0] r5_cfg = {r5[6], r5[5:4], r5[2:0]};
    assign cfg_bus = {6'b0, r8, r7, r6, r5_cfg, r4, r3, r2, r1[3:0]};
endmodule
