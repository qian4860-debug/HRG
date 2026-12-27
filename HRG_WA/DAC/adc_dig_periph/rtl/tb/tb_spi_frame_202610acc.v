`timescale 1ns/1ps
// ===========================================================================
// tb_spi_frame - scoreboard for SPIRegSlave read-out frame addressing
//
//   For readOutByteCnt = 14 / 11 / 8  (N = 3 / 2 / 1 channels) it checks that
//   the byte stream returned after 0xF0 is the MSB-aligned 112-bit container:
//       byte[k] (k = 0..N-1)  ==  readOutData[ (14-1-k)*8 +: 8 ]
//   i.e. the first byte is container byte 13 (= 0xE7) for EVERY N, and the
//   slave never re-decodes a frame byte as an instruction (which would leak
//   0x71/0x72 register reads into the frame tail).
//
//   readOutData pattern : byte13 = 0xE7 , byte i = i (i = 0..12)
//   roRegData pattern   : byte0 = 0xAA, byte1 = 0xBB  (0x71/0x72 leak markers)
// ===========================================================================
module tb_spi_frame;

    localparam integer T = 20;          // sclk period [ns]

    reg         nrst   = 1'b0;
    reg         burstMode = 1'b0;
    reg         RWMixEn   = 1'b0;
    reg  [3:0]  readOutByteCnt = 4'd14;

    reg         sclk = 1'b0;
    wire        nSck = ~sclk;
    reg         csn  = 1'b1;
    reg         mosi = 1'b0;
    wire        miso;

    wire [7:0]  rwRegAddr;
    reg  [7:0]  rwRegData = 8'h00;
    wire        roRegREn, readOutREn, roRegLockData;
    reg  [119:0] roRegData;
    reg  [111:0] readOutData;

    wire        rwFifoWEn;
    wire [15:0] rwFifoWData;

    SPIRegSlave #(
        .READ_OUT_SIZE (96),
        .RO_REG_SIZE   (120),
        .INS_READ_OUT  (8'hF0)
    ) dut (
        .nrst           (nrst),
        .burstMode      (burstMode),
        .RWMixEn        (RWMixEn),
        .readOutByteCnt (readOutByteCnt),
        .sclk           (sclk),
        .nSck           (nSck),
        .csn            (csn),
        .mosi           (mosi),
        .miso           (miso),
        .rwRegAddr      (rwRegAddr),
        .rwRegData      (rwRegData),
        .roRegREn       (roRegREn),
        .readOutREn     (readOutREn),
        .roRegLockData  (roRegLockData),
        .roRegData      (roRegData),
        .readOutData    (readOutData),
        .rwFifoFull     (1'b0),
        .rwFifoWEn      (rwFifoWEn),
        .rwFifoWData    (rwFifoWData)
    );

    integer i;
    initial begin
        for (i = 0; i < 14; i = i + 1)
            readOutData[8*i +: 8] = (i == 13) ? 8'hE7 : i[7:0];
        roRegData      = 120'h0;
        roRegData[7:0] = 8'hAA;      // 0x71 read-back marker
        roRegData[15:8]= 8'hBB;      // 0x72 read-back marker
    end

    reg bit_rx;
    task spi_bit(input b);
        begin
            mosi = b;
            #(T/2);
            sclk = 1'b1;             // slave samples mosi / master samples miso
            #1 bit_rx = miso;
            #(T/2 - 1);
            sclk = 1'b0;             // slave updates miso
        end
    endtask

    task spi_xfer(input [7:0] tx, output [7:0] rx);
        integer b;
        begin
            rx = 8'h00;
            for (b = 7; b >= 0; b = b - 1) begin
                spi_bit(tx[b]);
                rx[b] = bit_rx;
            end
        end
    endtask

    reg [7:0] got [0:15];
    reg [7:0] rx;

    task spi_read_frame(input [3:0] nbytes);
        integer k;
        begin
            csn = 1'b1; #(T);
            csn = 1'b0; #(T);
            spi_xfer(8'hF0, rx);
            for (k = 1; k <= nbytes; k = k + 1) begin
                spi_xfer(8'h00, rx);
                got[k-1] = rx;
            end
            csn = 1'b1; #(T);
        end
    endtask

    integer pass = 0, fail = 0, k, exp;

    task check_frame(input [3:0] nbytes, input [8*8:1] tag);
        begin
            readOutByteCnt = nbytes;
            #(T*2);
            spi_read_frame(nbytes);
            $write("[SCB] %0s bytes=%0d :", tag, nbytes);
            for (k = 0; k < nbytes; k = k + 1) $write(" %02h", got[k]);
            $write("\n");
            for (k = 0; k < nbytes; k = k + 1) begin
                exp = 14 - (k + 1);
                if (got[k] === readOutData[8*exp +: 8]) pass = pass + 1;
                else begin
                    fail = fail + 1;
                    if (fail <= 20)
                        $display("[SCB]   byte[%0d] MISMATCH : got %02h , expected %02h (container byte %0d)",
                                 k, got[k], readOutData[8*exp +: 8], exp);
                end
            end
        end
    endtask

    initial begin
        $display("[SCB] ===============================================");
        $display("[SCB]  SPIRegSlave read-out frame scoreboard");
        $display("[SCB]  golden : byte[k] == readOutData[(13-k)*8 +: 8], k = 0..N-1");
        $display("[SCB] ===============================================");

        csn = 1'b1;
        #(T*5);
        nrst = 1'b1;
        #(T*5);

        check_frame(4'd14, "N=3");
        check_frame(4'd11, "N=2");
        check_frame(4'd8,  "N=1");

        $display("[SCB] -----------------------------------------------");
        $display("[SCB]  pass=%0d fail=%0d", pass, fail);
        if (fail == 0) $display("[SCB]  RESULT : ALL SCOREBOARDS PASSED");
        else           $display("[SCB]  RESULT : FAILED");
        $display("[SCB] ===============================================");
        $finish;
    end

    initial begin
        #200_000;
        $display("[SCB] TIMEOUT");
        $fatal(1, "timeout");
    end
endmodule
