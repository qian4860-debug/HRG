# ============================================================================
# Synopsys DC (L-2016.03-SP1) 180 nm Synthesis Script for DBH 1830an18ba
# Supports BOTH CHIP_ID=0 (2255 @ 8.0ns/125MHz) & CHIP_ID=1 (2217 @ 9.52ns/8.0ns)
# ============================================================================
set SRC     [expr {[info exists ::env(ADC_SRC)]        ? $::env(ADC_SRC)        : [file normalize [file join [file dirname [info script]] ..]]}]
set WORK    [expr {[info exists ::env(ADC_WORK)]       ? $::env(ADC_WORK)       : [file normalize [file join $SRC .. work_dc]]}]
set CHIP_ID [expr {[info exists ::env(ADC_CHIP_ID)]    ? $::env(ADC_CHIP_ID)    : 0}]
set PERIOD  [expr {[info exists ::env(ADC_CLK_PERIOD)] ? $::env(ADC_CLK_PERIOD) : 8.000}]
set LIB     $::env(ADC_STD_DB)

file mkdir $WORK
file mkdir [file join $WORK WORK]
set_svf [file join $WORK pipe_adc_dig_top.svf]

set_app_var target_library [list $LIB]
set_app_var link_library   [list * $LIB]
set_app_var search_path    [concat $search_path [list $SRC/inc $SRC/core]]
define_design_lib WORK -path [file join $WORK WORK]
set_app_var hdlin_keep_signal_name all

set rtl_files [lsort [glob $SRC/core/*.v]]
analyze -format verilog -library WORK -define "DEFAULT_CHIP_ID=$CHIP_ID" $rtl_files
elaborate pipe_adc_dig_top -library WORK
current_design pipe_adc_dig_top
link

set ::env(ADC_CLK_PERIOD) $PERIOD
source [file join $SRC syn constraints.sdc]
set_max_fanout 24 [current_design]

# Prevent false CDC timing on 3-FF synchronizers & static pin-strap inputs
set_false_path -from [get_ports {mode_pin* lvds_pin* dith_pin rand_pin}]

redirect [file join $WORK check_pre.rpt] { check_design }
compile_ultra -no_autoungroup
redirect [file join $WORK area.rpt]       { report_area -hierarchy }
redirect [file join $WORK qor.rpt]        { report_qor }
redirect [file join $WORK timing_max.rpt] { report_timing -delay_type max -max_paths 10 -input_pins -nets -transition_time }
redirect [file join $WORK timing_min.rpt] { report_timing -delay_type min -max_paths 6 }
redirect [file join $WORK constraint.rpt] { report_constraint -all_violators }
redirect [file join $WORK check_post.rpt] { check_design }

change_names -rules verilog -hierarchy
write -format verilog -hierarchy -output [file join $WORK pipe_adc_dig_top.syn.v]
write_sdc [file join $WORK pipe_adc_dig_top.sdc]
write_sdf [file join $WORK pipe_adc_dig_top.sdf]
puts "DC_SYNTH_DONE CHIP_ID=$CHIP_ID PERIOD=$PERIOD"
exit
