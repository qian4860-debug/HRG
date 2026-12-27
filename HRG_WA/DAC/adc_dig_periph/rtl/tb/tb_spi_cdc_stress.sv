// B9 SPI regression for the 202610acc 3channels_newspi "new version":
// non-burst 2-byte frames {RW,ADDR[6:0]} + data, three 112-byte pages,
// page select 0x70, direct RO 0x71..0x7F, async-FIFO CDC to sysClk.
`timescale 1ns/1ps
module tb_spi_cdc_stress;
    reg clk = 1'b0;
    always #4 clk = ~clk;             // 125 MHz sysClk
    reg rst_n;
    reg spi_sclk, spi_cs_n, spi_mosi;
    wire spi_miso;
    reg [1:0] mode_pin, lvds_pin;
    reg dith_pin, rand_pin;
    reg [63:0] stat_in;
    wire [63:0] cfg_bus;
    reg dbg_we = 0;
    reg [7:0] dbg_addr = 0, dbg_wdata = 0;
    integer transient_errors = 0, write_errors = 0, read_errors = 0;
    integer boot_errors = 0, page_errors = 0, trials = 0, reads = 0;
    integer bytes_written = 0;
    reg monitor = 0;
    reg [63:0] mon_old, mon_new;
    adc_cfg_spi_top #(.CHIP_ID(1)) dut (
        .clk(clk), .rst_n(rst_n), .spi_cs_n(spi_cs_n), .spi_sclk(spi_sclk),
        .spi_mosi(spi_mosi), .spi_miso(spi_miso),
        .mode_pin(mode_pin), .lvds_pin(lvds_pin),
        .dith_pin(dith_pin), .rand_pin(rand_pin),
        .dbg_we(dbg_we), .dbg_addr(dbg_addr), .dbg_wdata(dbg_wdata),
        .stat_in(stat_in), .cfg_bus(cfg_bus)
    );
    always @(posedge clk) begin
        #1;
        if (monitor && cfg_bus !== mon_old && cfg_bus !== mon_new) begin
            transient_errors = transient_errors + 1;
            if (transient_errors < 8)
                $display("[SPI NEW] non-byte transient cfg_bus=%016h old=%016h new=%016h",
                    cfg_bus, mon_old, mon_new);
        end
    end
    function [63:0] pack_cfg(input [7:0] r1, r2, r3, r4, r5, r6, r7, r8);
        begin
            pack_cfg = {6'b0, r8, r7, r6, r5[6], r5[5:4], r5[2:0],
                        r4, r3, r2, r1[3:0]};
        end
    endfunction

    // Upstream spi_bit/spi_xfer style: slave samples MOSI on SCLK rise and
    // shifts MISO on SCLK fall; master samples MISO just after the rise.
    task automatic spi_byte(input [7:0] tx, output [7:0] rx, input integer half);
        integer b;
        reg rb;
        begin
            rx = 8'h00;
            for (b = 7; b >= 0; b = b - 1) begin
                spi_mosi = tx[b];
                #(half);
                spi_sclk = 1'b1;
                #1 rb = spi_miso;
                #(half - 1);
                spi_sclk = 1'b0;
                rx[b] = rb;
            end
        end
    endtask
    task automatic spi_write7(input [6:0] addr, input [7:0] data,
                              input integer half);
        reg [7:0] rx;
        begin
            spi_cs_n = 1'b1; #(half);
            spi_cs_n = 1'b0; #(half);
            spi_byte({1'b0, addr}, rx, half);
            spi_byte(data, rx, half);
            spi_cs_n = 1'b1; #(half);
        end
    endtask
    task automatic spi_read7(input [6:0] addr, output [7:0] data,
                             input integer half);
        reg [7:0] rx;
        begin
            spi_cs_n = 1'b1; #(half);
            spi_cs_n = 1'b0; #(half);
            spi_byte({1'b1, addr}, rx, half);
            spi_byte(8'h00, data, half);
            spi_cs_n = 1'b1; #(half);
        end
    endtask
    task automatic select_page(input [1:0] page, input integer half);
        begin
            spi_write7(7'h70, {6'b0, page}, half);
            repeat (12) @(posedge clk);
        end
    endtask

    reg [7:0] nv [1:8];
    reg [7:0] expb [1:8];
    reg [7:0] rdv;
    reg [63:0] expected, partial;
    integer t, j, half, waits, ri;
    reg [7:0] idv;
    initial begin
        mode_pin=0; lvds_pin=0; dith_pin=0; rand_pin=0;
        stat_in=64'h0123456789ABCDEF;
        spi_cs_n=1; spi_sclk=0; spi_mosi=0;
        rst_n=1'b1; #3; rst_n=1'b0;
        repeat(6) @(posedge clk);
        @(negedge clk); rst_n=1'b1;
        // Boot FSM programs page0 bytes1..8 through RWRegPG2 intWEn.
        repeat(40) @(posedge clk);
        expb[1]=8'h00; expb[2]=8'h00; expb[3]=8'h00; expb[4]=8'h00;
        expb[5]=8'h02; expb[6]=8'h00; expb[7]=8'h5A; expb[8]=8'hA5;
        expected = pack_cfg(expb[1],expb[2],expb[3],expb[4],expb[5],expb[6],expb[7],expb[8]);
        if (cfg_bus !== expected) begin
            boot_errors = boot_errors + 1;
            $display("[SPI NEW] boot defaults mismatch cfg=%016h exp=%016h", cfg_bus, expected);
        end
        // New RO window: 0x71..0x75 = stat_in[39:0], 0x76 = CHIP_ID(2217=07).
        for (j = 0; j < 5; j = j + 1) begin
            spi_read7(7'h71 + j[6:0], rdv, 25);
            if (rdv !== stat_in[j*8 +: 8]) begin
                read_errors = read_errors + 1;
                $display("[SPI NEW] RO[%02h]=%02h expected %02h",
                    8'h71+j, rdv, stat_in[j*8 +: 8]);
            end
        end
        spi_read7(7'h76, idv, 25);
        if (idv !== 8'h07) begin
            read_errors = read_errors + 1;
            $display("[SPI NEW] CHIP_ID RO got %02h expected 07", idv);
        end

        for (t = 0; t < 1000; t = t + 1) begin
            #($urandom_range(0, 23));   // random phase to 8 ns sysClk
            half = 25 + $urandom_range(0, 6);
            for (j = 1; j <= 8; j = j + 1) begin
                nv[j] = $urandom;
                mon_old = cfg_bus;
                expb[j] = nv[j];
                partial = pack_cfg(expb[1],expb[2],expb[3],expb[4],
                                   expb[5],expb[6],expb[7],expb[8]);
                mon_new = partial;
                monitor = 1'b1;
                spi_write7(j[6:0], nv[j], half);
                waits = 0;
                while (cfg_bus !== partial && waits < 96) begin
                    @(posedge clk); #2;
                    waits = waits + 1;
                end
                monitor = 1'b0;
                bytes_written = bytes_written + 1;
                if (cfg_bus !== partial) begin
                    write_errors = write_errors + 1;
                    if (write_errors < 10)
                        $display("[SPI NEW] byte commit timeout t=%0d addr=%0d waits=%0d cfg=%016h exp=%016h",
                            t, j, waits, cfg_bus, partial);
                end
            end
            // New 2-byte read-back: command {1,addr}, second byte is data.
            ri = 1 + $urandom_range(0, 7);
            spi_read7(ri[6:0], rdv, half);
            reads = reads + 1;
            if (rdv !== expb[ri]) begin
                read_errors = read_errors + 1;
                if (read_errors < 12)
                    $display("[SPI NEW] readback t=%0d addr=%0d got=%02h exp=%02h",
                        t, ri, rdv, expb[ri]);
            end
            trials = trials + 1;
        end

        // Upstream 3-page register file isolation through our B9 wrapper.
        select_page(2'd0, 25);
        spi_write7(7'h20, 8'hA0, 25); repeat(12) @(posedge clk);
        spi_read7(7'h20, rdv, 25);
        if (rdv !== 8'hA0) page_errors = page_errors + 1;
        select_page(2'd1, 25);
        spi_write7(7'h20, 8'hB1, 25); repeat(12) @(posedge clk);
        spi_read7(7'h20, rdv, 25);
        if (rdv !== 8'hB1) page_errors = page_errors + 1;
        select_page(2'd2, 25);
        spi_write7(7'h20, 8'hC2, 25); repeat(12) @(posedge clk);
        spi_read7(7'h20, rdv, 25);
        if (rdv !== 8'hC2) page_errors = page_errors + 1;
        select_page(2'd0, 25);
        spi_read7(7'h20, rdv, 25);
        if (rdv !== 8'hA0) page_errors = page_errors + 1;

        $display("============================================================");
        $display("SPI_202610ACC_NEW trials=%0d bytes=%0d reads=%0d boot_err=%0d transient_err=%0d write_err=%0d read_err=%0d page_err=%0d",
            trials, bytes_written, reads, boot_errors, transient_errors,
            write_errors, read_errors, page_errors);
        if (trials == 1000 && boot_errors == 0 && transient_errors == 0 &&
            write_errors == 0 && read_errors == 0 && page_errors == 0)
            $display("SPI_CDC_STRESS_PASS");
        else
            $display("SPI_CDC_STRESS_FAIL");
        $finish;
    end
endmodule
