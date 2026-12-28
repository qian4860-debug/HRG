# ============================================================================
# Item 3: Post-Route Signoff PrimeTime SPEF STA + SDF Export (SS / FF)
# ============================================================================
set corner   $env(PT_CORNER)
set netlist  $env(PT_NETLIST)
set sdc_file $env(PT_SDC)
set spef     $env(PT_SPEF)
set lib_db   $env(PT_LIB_DB)
set out_dir  $env(PT_OUT_DIR)
set top      "pipe_adc_dig_top"

set search_path [list . [file dirname $lib_db]]
set target_library [list [file tail $lib_db]]
set link_library   [list * [file tail $lib_db]]

read_verilog $netlist
current_design $top
link_design

read_sdc $sdc_file
set_propagated_clock [all_clocks]
read_parasitics -format spef $spef
complete_net_parasitics

update_timing -full
check_timing -verbose > $out_dir/pt_${corner}_check.rpt
report_analysis_coverage > $out_dir/pt_${corner}_cov.rpt
report_constraint -all_violators -verbose > $out_dir/pt_${corner}_vio.rpt
report_timing -delay_type max -slack_lesser_than 999 -max_paths 20 -transition_time -capacitance -nets -input_pins > $out_dir/pt_${corner}_setup.rpt
report_timing -delay_type min -slack_lesser_than 999 -max_paths 20 -transition_time -capacitance -nets -input_pins > $out_dir/pt_${corner}_hold.rpt
report_clock_timing -type summary > $out_dir/pt_${corner}_clk.rpt
write_sdf -version 2.1 -context verilog $out_dir/${top}_${corner}.sdf

puts "=== PT_POSTROUTE_DONE $corner ==="
quit
