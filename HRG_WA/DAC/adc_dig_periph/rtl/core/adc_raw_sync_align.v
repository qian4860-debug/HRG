// B0: raw capture, 15-comparator popcount/bubble diagnostics, pipeline align.
module adc_raw_sync_align #(
    parameter CHIP_ID = 0
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clear,
    input  wire        in_valid,
    input  wire        sar_done,
    input  wire [3:0]  s1_bin,
    input  wire [14:0] s1_therm,
    input  wire [13:0] sar_bits_in,
    input  wire        clear_diag,
    output reg         out_valid,
    output reg  signed [4:0] s1_out,
    output reg  [13:0] sar_bits_out,
    output reg         bubble_event,
    output reg  [3:0]  bubble_count_sample,
    output reg         done_miss_pulse,
    output reg  [15:0] bubble_err_cnt,
    output reg  [15:0] done_miss_cnt
);
    integer i;
    reg [4:0] pc;
    reg [3:0] bc;
    reg [13:0] infl;
    always @(posedge clk) begin
        if (!rst_n) begin
            out_valid <= 1'b0;
            s1_out <= 5'sd0;
            sar_bits_out <= 14'd0;
            bubble_event <= 1'b0;
            bubble_count_sample <= 4'd0;
            done_miss_pulse <= 1'b0;
            bubble_err_cnt <= 16'd0;
            done_miss_cnt <= 16'd0;
        end else begin
            if (clear_diag) begin
                bubble_err_cnt <= 16'd0;
                done_miss_cnt <= 16'd0;
            end
            done_miss_pulse <= 1'b0;
            bubble_event <= 1'b0;
            bubble_count_sample <= 4'd0;
            if (clear) begin
                out_valid <= 1'b0;
            end else if (in_valid) begin
                if (!sar_done) begin
                    out_valid <= 1'b0;
                    done_miss_pulse <= 1'b1;
                    done_miss_cnt <= done_miss_cnt + 16'd1;
                end else begin
                    out_valid <= 1'b1;
                    sar_bits_out <= (CHIP_ID == 0) ? {2'b00, sar_bits_in[11:0]} : sar_bits_in;
                    if (CHIP_ID == 0) begin
                        s1_out <= {s1_bin[3], s1_bin};
                    end else begin
                        pc = 5'd0;
                        for (i = 0; i < 15; i = i + 1)
                            pc = pc + {4'd0, s1_therm[i]};
                        s1_out <= ($signed({1'b0, pc}) <<< 1) - 5'sd15;
                        // A bubble is a high bit above a low adjacent bit.
                        infl = 14'd0;
                        for (i = 0; i < 14; i = i + 1)
                            infl[i] = s1_therm[i+1] & ~s1_therm[i];
                        bc = 4'd0;
                        for (i = 0; i < 14; i = i + 1)
                            bc = bc + {3'd0, infl[i]};
                        bubble_count_sample <= bc;
                        bubble_event <= (bc != 4'd0);
                        bubble_err_cnt <= bubble_err_cnt + {12'd0, bc};
                    end
                end
            end else begin
                out_valid <= 1'b0;
            end
        end
    end
endmodule
