// ============================================================================
// B0: Raw capture, 15-bit thermometer Wallace/Popcount bubble correction,
//     bubble & SAR-timeout diagnostic counters (SPI-clearable).
// ============================================================================
module adc_raw_sync_align #(
    parameter CHIP_ID = 0
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               clear,
    input  wire               clear_diag,
    input  wire               in_valid,
    input  wire               sar_done,
    input  wire [3:0]         s1_bin,
    input  wire [14:0]        s1_therm,
    input  wire [13:0]        sar_bits_in,
    output reg                out_valid,
    output reg  signed [4:0]  s1_out,
    output reg  [13:0]        sar_bits_out,
    output reg                bubble_event,
    output reg  [3:0]         bubble_count_sample,
    output reg                done_miss_pulse,
    output reg  [15:0]        bubble_err_cnt,
    output reg  [15:0]        done_miss_cnt
);
    // Balanced 15-bit popcount tree (4-level adder tree)
    wire [1:0] p2_0 = {1'b0, s1_therm[0]}  + {1'b0, s1_therm[1]};
    wire [1:0] p2_1 = {1'b0, s1_therm[2]}  + {1'b0, s1_therm[3]};
    wire [1:0] p2_2 = {1'b0, s1_therm[4]}  + {1'b0, s1_therm[5]};
    wire [1:0] p2_3 = {1'b0, s1_therm[6]}  + {1'b0, s1_therm[7]};
    wire [1:0] p2_4 = {1'b0, s1_therm[8]}  + {1'b0, s1_therm[9]};
    wire [1:0] p2_5 = {1'b0, s1_therm[10]} + {1'b0, s1_therm[11]};
    wire [1:0] p2_6 = {1'b0, s1_therm[12]} + {1'b0, s1_therm[13]};
    wire [2:0] p4_0 = {1'b0, p2_0} + {1'b0, p2_1};
    wire [2:0] p4_1 = {1'b0, p2_2} + {1'b0, p2_3};
    wire [2:0] p4_2 = {1'b0, p2_4} + {1'b0, p2_5};
    wire [2:0] p4_3 = {1'b0, p2_6} + {2'b00, s1_therm[14]};
    wire [3:0] p8_0 = {1'b0, p4_0} + {1'b0, p4_1};
    wire [3:0] p8_1 = {1'b0, p4_2} + {1'b0, p4_3};
    wire [4:0] popcount_w = {1'b0, p8_0} + {1'b0, p8_1};

    // Adjacent bubble detector: bit[i+1]==1 above bit[i]==0
    wire [13:0] bub_vec = s1_therm[14:1] & ~s1_therm[13:0];
    wire [1:0] b2_0 = {1'b0, bub_vec[0]}  + {1'b0, bub_vec[1]};
    wire [1:0] b2_1 = {1'b0, bub_vec[2]}  + {1'b0, bub_vec[3]};
    wire [1:0] b2_2 = {1'b0, bub_vec[4]}  + {1'b0, bub_vec[5]};
    wire [1:0] b2_3 = {1'b0, bub_vec[6]}  + {1'b0, bub_vec[7]};
    wire [1:0] b2_4 = {1'b0, bub_vec[8]}  + {1'b0, bub_vec[9]};
    wire [1:0] b2_5 = {1'b0, bub_vec[10]} + {1'b0, bub_vec[11]};
    wire [1:0] b2_6 = {1'b0, bub_vec[12]} + {1'b0, bub_vec[13]};
    wire [2:0] b4_0 = {1'b0, b2_0} + {1'b0, b2_1};
    wire [2:0] b4_1 = {1'b0, b2_2} + {1'b0, b2_3};
    wire [2:0] b4_2 = {1'b0, b2_4} + {1'b0, b2_5};
    wire [3:0] b8_0 = {1'b0, b4_0} + {1'b0, b4_1};
    wire [3:0] b8_1 = {1'b0, b4_2} + {2'b00, b2_6};
    wire [3:0] bub_cnt_w = b8_0 + b8_1;

    wire [16:0] bub_sum_w  = {1'b0, bubble_err_cnt} + {13'd0, bub_cnt_w};
    wire [16:0] miss_sum_w = {1'b0, done_miss_cnt}  + 17'd1;

    always @(posedge clk) begin
        if (!rst_n) begin
            out_valid           <= 1'b0;
            s1_out              <= 5'sd0;
            sar_bits_out        <= 14'd0;
            bubble_event        <= 1'b0;
            bubble_count_sample <= 4'd0;
            done_miss_pulse     <= 1'b0;
            bubble_err_cnt      <= 16'd0;
            done_miss_cnt       <= 16'd0;
        end else begin
            done_miss_pulse     <= 1'b0;
            bubble_event        <= 1'b0;
            bubble_count_sample <= 4'd0;

            if (clear_diag) begin
                bubble_err_cnt <= 16'd0;
                done_miss_cnt  <= 16'd0;
            end

            if (clear) begin
                out_valid <= 1'b0;
            end else if (in_valid) begin
                if (!sar_done) begin
                    out_valid       <= 1'b0;
                    done_miss_pulse <= 1'b1;
                    if (!clear_diag)
                        done_miss_cnt <= miss_sum_w[16] ? 16'hFFFF : miss_sum_w[15:0];
                end else begin
                    out_valid <= 1'b1;
                    if (CHIP_ID == 0) begin
                        s1_out       <= {s1_bin[3], s1_bin};
                        sar_bits_out <= {2'b00, sar_bits_in[11:0]};
                    end else begin
                        s1_out              <= ($signed({1'b0, popcount_w}) <<< 1) - 6'sd15;
                        sar_bits_out        <= sar_bits_in;
                        bubble_count_sample <= bub_cnt_w;
                        bubble_event        <= (bub_cnt_w != 4'd0);
                        if (!clear_diag)
                            bubble_err_cnt <= bub_sum_w[16] ? 16'hFFFF : bub_sum_w[15:0];
                    end
                end
            end else begin
                out_valid <= 1'b0;
            end
        end
    end
endmodule
