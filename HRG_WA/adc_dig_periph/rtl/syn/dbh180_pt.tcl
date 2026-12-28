# ============================================================================
# Synopsys PrimeTime (O-2018.06-SP1) Multi-Corner Signoff STA (SS Setup / FF Hold)
# ============================================================================
set WORK   $::env(ADC_WORK)
set DB_SS  $::env(ADC_STD_DB_SS)
set DB_FF  $::env(ADC_STD_DB_FF)
set CORNER [expr {[info exists ::env(ADC_PT_CORNER)] ? $::env(ADC_PT_CORNER) : "SS"}]

if {$CORNER eq "FF"} {
    set_app_var target_library [list $DB_FF]
    set_app_var link_library   [list * $DB_FF]
} else {
    set_app_var target_library [list $DB_SS]
    set_app_var link_library   [list * $DB_SS]
}

read_verilog [file join $WORK pipe_adc_dig_top.syn.v]
current_design pipe_adc_dig_top
link_design
read_sdc [file join $WORK pipe_adc_dig_top.sdc]

update_timing -full
redirect [file join $WORK pt_${CORNER}_check.rpt]      { check_timing -verbose }
redirect [file join $WORK pt_${CORNER}_constraint.rpt] { report_constraint -all_violators }
redirect [file join $WORK pt_${CORNER}_setup.rpt]      { report_timing -delay_type max -slack_lesser_than 999.0 -max_paths 5 -transition_time -nets }
redirect [file join $WORK pt_${CORNER}_hold.rpt]       { report_timing -delay_type min -slack_lesser_than 999.0 -max_paths 5 -transition_time -nets }
puts "PT_STA_DONE CORNER=$CORNER"
exit
