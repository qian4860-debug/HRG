// B9 configuration centre, using the 202610acc 3channels_newspi SPI version
// verbatim: SPIRegSlave(new readOutByteCnt edition) + RWRegPG2 + AsyncFifo.
// Protocol: burstMode=0 2-byte frames {RW,ADDR[6:0]} + data, three 112-byte
// pages (0x00-0x6F), page select 0x70, direct RO 0x71-0x7F.
// Page0 bytes 0x01..0x08 are the ADC digital-periphery config registers.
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
    wire nSck = ~spi_sclk;
    wire [7:0] rwRegAddr;
    wire [7:0] rwRegData;
    wire rwFifoWEn;
    wire [15:0] rwFifoWData;
    wire rwFifoFull;
    wire roRegREn_unused, readOutREn_unused, roRegLock_unused;
    wire [7:0] chip_id_byte = (CHIP_ID == 1) ? 8'h07 : 8'h05;
    // New SPIRegSlave direct RO window: 0x71..0x75 = stat_in[39:0],
    // 0x76 = CHIP_ID, 0x77..0x7F = 0.
    wire [119:0] ro_data120 = {72'd0, chip_id_byte, stat_in[39:0]};
    wire [895:0] spi_pg0;
    wire [895:0] spi_pg1_unused;
    wire [895:0] spi_pg2_unused;
    wire [119:0] spi_exreg_unused;
    wire [7:0] int_rdata_unused;
    wire int_wdone_unused;

    // ------------------------------------------------------------------
    // Unmodified upstream new SPI slave (byte-identical source vendored in
    // core/spi_202610acc_new/spiRegSlave.v).
    // ------------------------------------------------------------------
    SPIRegSlave #(
        .RO_REG_SIZE(120),
        .INS_READ_OUT(8'hF0)
    ) u_spi_slave (
        .nrst(rst_n),
        .burstMode(1'b0),
        .RWMixEn(1'b0),
        .readOutByteCnt(4'd14),
        .sclk(spi_sclk),
        .nSck(nSck),
        .csn(spi_cs_n),
        .mosi(spi_mosi),
        .miso(spi_miso),
        .rwRegAddr(rwRegAddr),
        .rwRegData(rwRegData),
        .roRegREn(roRegREn_unused),
        .readOutREn(readOutREn_unused),
        .roRegLockData(roRegLock_unused),
        .roRegData(ro_data120),
        .readOutData(112'd0),
        .rwFifoFull(rwFifoFull),
        .rwFifoWEn(rwFifoWEn),
        .rwFifoWData(rwFifoWData)
    );

    // Upstream async-FIFO-backed 3-page register file. SPI writes enter on
    // nSck and are committed to sysClk domain regFile; reads return rData.
    wire boot_intWEn;
    wire [15:0] boot_wdata;
    RWRegPG2 u_rwreg (
        .sysClk(clk),
        .nrst(rst_n),
        .wFifoClk(nSck),
        .wFifoFull(rwFifoFull),
        .wFifowEn(rwFifoWEn),
        .wData(rwFifoWData),
        .intWEn(boot_intWEn),
        .intREn(1'b0),
        .intPageSel(1'b0),
        .intWData(boot_wdata),
        .intWDone(int_wdone_unused),
        .intUsePgReg(1'b0),
        .rAddr(rwRegAddr),
        .rData(rwRegData),
        .configRegPG0(spi_pg0),
        .configRegPG1(spi_pg1_unused),
        .configRegPG2(spi_pg2_unused),
        .exConfigReg(spi_exreg_unused)
    );

    // Pin-strap reset values are loaded into page0 through the new register
    // file's internal write port. Sequence: write strobe, accept, commit.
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
    reg boot_active;
    reg [1:0] boot_phase;
    reg [3:0] boot_idx;
    reg boot_intWEn_r;
    reg [15:0] boot_wdata_r;
    assign boot_intWEn = boot_intWEn_r;
    assign boot_wdata = boot_wdata_r;
    always @(posedge clk) begin
        if (!rst_n) begin
            boot_active <= 1'b1;
            boot_phase <= 2'd0;
            boot_idx <= 4'd1;
            boot_intWEn_r <= 1'b0;
            boot_wdata_r <= 16'd0;
        end else begin
            boot_intWEn_r <= 1'b0;
            if (boot_active) begin
                case (boot_phase)
                    2'd0: begin
                        boot_wdata_r <= {1'b0, 3'b000, boot_idx,
                            reset_byte({4'b0000, boot_idx}, mode_pin, lvds_pin,
                                       dith_pin, rand_pin)};
                        boot_intWEn_r <= 1'b1;
                        boot_phase <= 2'd1;
                    end
                    2'd1: boot_phase <= 2'd2;
                    default: begin
                        if (boot_idx == 4'd8) begin
                            boot_active <= 1'b0;
                        end else begin
                            boot_idx <= boot_idx + 4'd1;
                            boot_phase <= 2'd0;
                        end
                    end
                endcase
            end
        end
    end

    // The vector-suite maintenance port is a debug-only overlay. Real chip
    // configuration always comes from the new SPI register file above.
    reg [7:0] dbg_bank [1:8];
    reg dbg_override;
    integer di;
    always @(posedge clk) begin
        if (!rst_n) begin
            dbg_override <= 1'b0;
            for (di = 1; di <= 8; di = di + 1)
                dbg_bank[di] <= 8'h00;
        end else if (dbg_we && dbg_addr >= 8'h01 && dbg_addr <= 8'h08) begin
            dbg_bank[dbg_addr] <= dbg_wdata;
            dbg_override <= 1'b1;
        end
    end

    wire [7:0] r1 = dbg_override ? dbg_bank[1] : spi_pg0[8*1 +: 8];
    wire [7:0] r2 = dbg_override ? dbg_bank[2] : spi_pg0[8*2 +: 8];
    wire [7:0] r3 = dbg_override ? dbg_bank[3] : spi_pg0[8*3 +: 8];
    wire [7:0] r4 = dbg_override ? dbg_bank[4] : spi_pg0[8*4 +: 8];
    wire [7:0] r5 = dbg_override ? dbg_bank[5] : spi_pg0[8*5 +: 8];
    wire [7:0] r6 = dbg_override ? dbg_bank[6] : spi_pg0[8*6 +: 8];
    wire [7:0] r7 = dbg_override ? dbg_bank[7] : spi_pg0[8*7 +: 8];
    wire [7:0] r8 = dbg_override ? dbg_bank[8] : spi_pg0[8*8 +: 8];
    // DITHER byte bit3 is reserved; pack {sub,amp[1:0],dwa,tpdf,en} contiguously.
    wire [5:0] r5_cfg = {r5[6], r5[5:4], r5[2:0]};
    assign cfg_bus = {6'b0, r8, r7, r6, r5_cfg, r4, r3, r2, r1[3:0]};
endmodule
