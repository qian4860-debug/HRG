# Synopsys DC L-2016.03-SP1 synthesis/timing template (1830an18ba SS).
# Run: ADC_SRC=<rtl> ADC_WORK=<work> dc_shell -f dbh180_dc.tcl
set SRC [expr {[info exists ::env(ADC_SRC)] ? $::env(ADC_SRC) : [file normalize [file join [file dirname [info script]] ..]]}]
set WORK [expr {[info exists ::env(ADC_WORK)] ? $::env(ADC_WORK) : [file normalize [file join $SRC .. work_dc]]}]
file mkdir $WORK
file mkdir [file join $WORK WORK]
if {![info exists ::env(ADC_STD_DB)]} {
    puts "ERROR: set ADC_STD_DB to the DBH 1830an18ba standard-cell DB"
    exit 2
}
set LIB $::env(ADC_STD_DB)
set_app_var target_library [list $LIB]
set_app_var link_library [list * $LIB]
set_app_var search_path [concat $search_path [list $SRC/inc $SRC/core]]
define_design_lib WORK -path [file join $WORK WORK]
set_app_var hdlin_keep_signal_name all

set rtl_files [list]
foreach f [lsort [glob $SRC/core/*.v]] { lappend rtl_files $f }
# 202610acc new SPI stack is vendored verbatim in this subdirectory.
foreach f [lsort [glob $SRC/core/spi_202610acc_new/*.v]] { lappend rtl_files $f }
analyze -format verilog -library WORK $rtl_files
elaborate pipe_adc_dig_top -library WORK
current_design pipe_adc_dig_top
link

set CLK_PERIOD 8.000
if {[info exists ::env(ADC_CLK_PERIOD)]} { set CLK_PERIOD $::env(ADC_CLK_PERIOD) }
create_clock -name adc_clk -period $CLK_PERIOD [get_ports clk]
set_clock_uncertainty 0.25 [get_clocks adc_clk]
create_clock -name spi_sclk -period 50.000 [get_ports spi_sclk]
set_clock_groups -asynchronous -group [get_clocks adc_clk] -group [get_clocks spi_sclk]
set_input_delay 0.35 -clock adc_clk [remove_from_collection [all_inputs] [get_ports {clk spi_sclk}]]
set_output_delay 0.35 -clock adc_clk [all_outputs]
set_load 0.02 [all_outputs]
set_max_fanout 24 [current_design]

redirect [file join $WORK check_pre.rpt] { check_design }
compile -map_effort high -area_effort low
redirect [file join $WORK area.rpt] { report_area -hierarchy }
redirect [file join $WORK qor.rpt] { report_qor }
redirect [file join $WORK timing_max.rpt] { report_timing -delay_type max -max_paths 8 -input_pins -nets -transition_time }
redirect [file join $WORK timing_min.rpt] { report_timing -delay_type min -max_paths 4 }
redirect [file join $WORK constraint.rpt] { report_constraint -all_violators }
redirect [file join $WORK check_post.rpt] { check_design }
write -format verilog -hierarchy -output [file join $WORK pipe_adc_dig_top.syn.v]
write_sdc [file join $WORK pipe_adc_dig_top.sdc]
puts "DC_SYNTH_DONE"
exit
