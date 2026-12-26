// 1000 async-phase SPI writes, shadow reads, status reads and 0xFF commits.
`timescale 1ns/1ps
module tb_spi_cdc_stress;
    reg clk = 1'b0;
    always #4 clk = ~clk;             // 125 MHz ADC clock
    reg rst_n;
    reg spi_sclk, spi_cs_n, spi_mosi;
    wire spi_miso;
    reg [1:0] mode_pin, lvds_pin;
    reg dith_pin, rand_pin;
    reg [63:0] stat_in;
    wire [63:0] cfg_bus;
    reg dbg_we = 0;
    reg [7:0] dbg_addr = 0, dbg_wdata = 0;
    integer atomic_errors = 0, value_errors = 0, read_errors = 0;
    integer phase_errors = 0, trials = 0, reads = 0;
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
            atomic_errors = atomic_errors + 1;
            if (atomic_errors < 8)
                $display("[SPI CDC] TORN cfg_bus=%016h old=%016h new=%016h",
                    cfg_bus, mon_old, mon_new);
        end
    end
    function [63:0] pack_cfg(input [7:0] r1, r2, r3, r4, r5, r6, r7, r8);
        begin
            pack_cfg = {6'b0, r8, r7, r6, r5[6], r5[5:4], r5[2:0],
                        r4, r3, r2, r1[3:0]};
        end
    endfunction
    task automatic spi_xfer(input [15:0] tx, output [7:0] rx,
                            input integer half);
        integer i;
        reg [7:0] rv;
        begin
            rv = 8'h00;
            @(negedge clk);
            spi_sclk = 1'b0;
            spi_cs_n = 1'b0;
            #(half);
            for (i = 15; i >= 0; i = i - 1) begin
                spi_sclk = 1'b0;
                spi_mosi = tx[i];
                #(half);
                spi_sclk = 1'b1;
                #1;
                if (i <= 8 && i >= 1)
                    rv = {rv[6:0], spi_miso};
                #(half - 1);
            end
            spi_sclk = 1'b0;
            spi_cs_n = 1'b1;
            #(half);
            rx = rv;
        end
    endtask
    task automatic spi_write(input [7:0] addr, input [7:0] data,
                             input integer half);
        reg [7:0] rx;
        begin
            spi_xfer({1'b0, addr[6:0], data}, rx, half);
        end
    endtask
    task automatic spi_read(input [7:0] addr, output [7:0] data,
                            input integer half);
        reg [7:0] rx;
        begin
            spi_xfer({1'b1, addr[6:0], 8'h00}, rx, half);
            data = rx;
        end
    endtask

    reg [7:0] nv [1:8];
    reg [7:0] rdv;
    reg [63:0] expected;
    integer t, j, half, waits;
    reg [7:0] idv;
    initial begin
        mode_pin=0; lvds_pin=0; dith_pin=0; rand_pin=0;
        stat_in=64'h0123456789ABCDEF;
        spi_cs_n=1; spi_sclk=0; spi_mosi=0;
        rst_n=1'b1; #3; rst_n=1'b0;
        repeat(6) @(posedge clk);
        @(negedge clk); rst_n=1'b1;
        #20;
        fork
            begin : init_seed
                integer dummy;
                dummy = $urandom(32'h4C544332);
            end
        join
        // Read chip ID and RO status bytes.
        spi_read(8'h00, idv, 25);
        if (idv !== 8'h07) begin
            read_errors = read_errors + 1;
            $display("[SPI CDC] ID read got %02h expected 07", idv);
        end
        for (j = 0; j < 8; j = j + 1) begin
            spi_read(8'h50 + j[7:0], rdv, 25);
            if (rdv !== stat_in[j*8 +: 8]) begin
                read_errors = read_errors + 1;
                $display("[SPI CDC] STAT[%02h] got %02h expected %02h",
                    8'h50+j, rdv, stat_in[j*8 +: 8]);
            end
        end
        for (t = 0; t < 1000; t = t + 1) begin
            // Random launch phase relative to the 8 ns ADC clock.
            #($urandom_range(0, 23));
            half = 25 + $urandom_range(0, 6);
            mon_old = cfg_bus;
            for (j = 1; j <= 8; j = j + 1) begin
                nv[j] = $urandom;
                spi_write(j[7:0], nv[j], half);
            end
            // Shadow writes alone must never disturb active configuration.
            if (cfg_bus !== mon_old) begin
                value_errors = value_errors + 1;
                $display("[SPI CDC] shadow write leaked to active at trial %0d", t);
            end
            expected = pack_cfg(nv[1],nv[2],nv[3],nv[4],nv[5],nv[6],nv[7],nv[8]);
            mon_old = cfg_bus;
            mon_new = expected;
            monitor = 1'b1;
            spi_write(8'hFF, 8'h01, half);
            waits = 0;
            while (cfg_bus !== expected && waits < 64) begin
                @(posedge clk); #2;
                waits = waits + 1;
            end
            monitor = 1'b0;
            if (cfg_bus !== expected) begin
                value_errors = value_errors + 1;
                $display("[SPI CDC] commit mismatch t=%0d waits=%0d exp=%016h got=%016h",
                    t, waits, expected, cfg_bus);
            end
            // Read back a random shadow byte and verify the MISO path.
            j = 1 + $urandom_range(0, 7);
            spi_read(j[7:0], rdv, half);
            reads = reads + 1;
            if (rdv !== nv[j]) begin
                read_errors = read_errors + 1;
                if (read_errors < 10)
                    $display("[SPI CDC] readback t=%0d addr=%0d got=%02h exp=%02h",
                        t, j, rdv, nv[j]);
            end
            if ((t % 50) == 49) begin
                // Recheck ID after many async clocks.
                spi_read(8'h00, idv, 25);
                if (idv !== 8'h07) read_errors = read_errors + 1;
                if ((t % 100) == 99) spi_read(8'h53, rdv, 25);
            end
            trials = trials + 1;
        end
        $display("============================================================");
        $display("SPI_CDC trials=%0d shadow_reads=%0d atomic_errors=%0d value_errors=%0d read_errors=%0d phase_errors=%0d",
            trials, reads, atomic_errors, value_errors, read_errors, phase_errors);
        if (trials == 1000 && atomic_errors == 0 && value_errors == 0 &&
            read_errors == 0 && phase_errors == 0)
            $display("SPI_CDC_STRESS_PASS");
        else
            $display("SPI_CDC_STRESS_FAIL");
        $finish;
    end
endmodule
