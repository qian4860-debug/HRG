# ============================================================================
# Shared SDC Constraints for pipe_adc_dig_top (125 MHz 2255 / 105 MHz 2217)
# ============================================================================
set CLK_PERIOD [expr {[info exists ::env(ADC_CLK_PERIOD)] ? $::env(ADC_CLK_PERIOD) : 8.000}]
create_clock -name adc_clk  -period $CLK_PERIOD [get_ports clk]
set_clock_uncertainty -setup 0.25 [get_clocks adc_clk]
set_clock_uncertainty -hold  0.10 [get_clocks adc_clk]

create_clock -name spi_sclk -period 50.000 [get_ports spi_sclk]
set_clock_uncertainty -setup 0.50 [get_clocks spi_sclk]
set_clock_uncertainty -hold  0.15 [get_clocks spi_sclk]

set_clock_groups -asynchronous -group [get_clocks adc_clk] -group [get_clocks spi_sclk]

# Inputs & Outputs
set adc_inputs [remove_from_collection [all_inputs] [get_ports {clk spi_sclk spi_cs_n spi_mosi}]]
set spi_inputs [get_ports {spi_cs_n spi_mosi}]
set adc_outputs [remove_from_collection [all_outputs] [get_ports {spi_miso}]]

set_input_delay  0.35 -clock adc_clk  $adc_inputs
set_input_delay  2.00 -clock spi_sclk $spi_inputs
set_output_delay 0.35 -clock adc_clk  $adc_outputs
set_output_delay 2.00 -clock spi_sclk [get_ports spi_miso]
set_load 0.02 [all_outputs]
