# ============================================================================
# Item 3: Post-Route Formality LEC (Golden RTL vs Innovus-Routed Gate Netlist)
# ============================================================================
set rtl_dir  $env(FM_RTL_DIR)
set chip_id  $env(FM_CHIP_ID)
set imp_v    $env(FM_IMP_V)
set lib_db   $env(FM_LIB_DB)
set out_dir  $env(FM_OUT_DIR)
set svf_file $env(FM_SVF)

set_host_options -max_cores 8
set_app_var synopsys_auto_setup true
if {[file isdirectory "/opt/synopsys/syn/L-2016.03-SP1"]} {
    set_app_var hdlin_dwroot "/opt/synopsys/syn/L-2016.03-SP1"
}
if {[file exists $svf_file]} {
    set_svf $svf_file
}
set_app_var hdlin_unresolved_modules error
set_app_var search_path [list "$rtl_dir/inc" "$rtl_dir/core"]
set_app_var verification_failing_point_limit 0

# Reference container: Golden RTL
set fm_def "$out_dir/fm_chip_id.v"
set fh [open $fm_def "w"]
puts $fh "`define DEFAULT_CHIP_ID $chip_id"
close $fh

set rtl_files [concat [list $fm_def] [lsort [glob "$rtl_dir/core/*.v"]]]
read_verilog -r $rtl_files
set_top r:/WORK/pipe_adc_dig_top

# Implementation container: Innovus Post-Route Netlist
read_db -i $lib_db
read_verilog -i $imp_v
set_top i:/WORK/pipe_adc_dig_top

match
report_unmatched_points > $out_dir/fm_unmatched.rpt
set ok [verify]
report_status > $out_dir/fm_postroute_summary.rpt
if {$ok} {
    puts "=== FM_POSTROUTE_LEC_SUCCEEDED CHIP_ID=$chip_id ==="
} else {
    report_failing_points > $out_dir/fm_failing.rpt
    puts "=== FM_POSTROUTE_LEC_FAILED CHIP_ID=$chip_id ==="
}
quit
