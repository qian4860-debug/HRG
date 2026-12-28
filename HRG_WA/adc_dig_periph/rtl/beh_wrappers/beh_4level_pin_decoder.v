// ============================================================================
// Behavioral (Non-Synthesizable) 4-Level Window Comparator Pin Decoder
//   Thresholds: 1/6 VDD, 1/2 VDD, 5/6 VDD (per LTC2255/LTC2217 datasheets).
// ============================================================================
`timescale 1ns/1ps
module beh_4level_pin_decoder (
    input  real       v_pin,
    input  real       vdd,
    output reg  [1:0] code_2b
);
    always @* begin
        if (v_pin < (vdd / 6.0))
            code_2b = 2'b00; // 0 V
        else if (v_pin < (vdd / 2.0))
            code_2b = 2'b01; // 1/3 VDD
        else if (v_pin < (5.0 * vdd / 6.0))
            code_2b = 2'b10; // 2/3 VDD
        else
            code_2b = 2'b11; // VDD
    end
endmodule
