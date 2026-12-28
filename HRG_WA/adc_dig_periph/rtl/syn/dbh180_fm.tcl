# ============================================================================
# Synopsys Formality (O-2018.06-SP1) RTL-vs-Gate Formal Equivalence Check (LEC)
# ============================================================================
set SRC     $::env(ADC_SRC)
set WORK    $::env(ADC_WORK)
set CHIP_ID $::env(ADC_CHIP_ID)
set LIB     $::env(ADC_STD_DB)

set_host_options -max_cores 8
set_app_var synopsys_auto_setup true
if {[file isdirectory "/opt/synopsys/syn/L-2016.03-SP1"]} {
    set_app_var hdlin_dwroot "/opt/synopsys/syn/L-2016.03-SP1"
}
set_svf [file join $WORK pipe_adc_dig_top.svf]
set_app_var hdlin_unresolved_modules error
set_app_var search_path [list $SRC/inc $SRC/core]
set_app_var verification_failing_point_limit 0
set_app_var verification_timeout_limit "00:05:00"

# Pass CHIP_ID cleanly via a 1-line macro file (100% portable across FM versions)
set def_file [file join $WORK fm_chip_id.v]
set fh [open $def_file w]
puts $fh "`define DEFAULT_CHIP_ID $CHIP_ID"
close $fh

# Reference (RTL)
set rtl_files [concat [list $def_file] [lsort [glob $SRC/core/*.v]]]
read_verilog -r $rtl_files
set_top r:/WORK/pipe_adc_dig_top

# Implementation (Synthesized Gate Netlist)
read_db -i $LIB
read_verilog -i [file join $WORK pipe_adc_dig_top.syn.v]
set_top i:/WORK/pipe_adc_dig_top

match
verify
redirect [file join $WORK fm_lec_summary.rpt] {
    report_guidance -summary
    report_matched_points -status unread
    report_unmatched_points
    report_failing_points
    report_aborted_points
    report_status
}
puts "FM_LEC_DONE CHIP_ID=$CHIP_ID"
exit
