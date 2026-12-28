# ============================================================================
# Vivado 2025.1 Artix-7 (xc7a100tfgg484-2) OOC Synthesis & Implementation Script
# Ready for FPGA build on any host with Vivado 2025.1 installed.
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
set rtl_dir    [file normalize [file join $script_dir ..]]
set out_dir    [file normalize [file join $rtl_dir .. results fpga_artix7]]
file mkdir $out_dir

create_project -in_memory -part xc7a100tfgg484-2
set_property include_dirs [list $rtl_dir/inc] [current_fileset]
foreach f [lsort [glob $rtl_dir/core/*.v]] { read_verilog $f }
read_xdc [file join $script_dir constraints.sdc]

synth_design -top pipe_adc_dig_top -part xc7a100tfgg484-2 -mode out_of_context -generic CHIP_ID=1
report_utilization -file [file join $out_dir util_synth.rpt]
report_timing_summary -file [file join $out_dir timing_synth.rpt]
report_drc -file [file join $out_dir drc_synth.rpt]

opt_design
place_design
route_design
report_utilization -file [file join $out_dir util_impl.rpt]
report_timing_summary -file [file join $out_dir timing_impl.rpt]
report_drc -file [file join $out_dir drc_impl.rpt]
write_verilog -force [file join $out_dir pipe_adc_dig_top_post_impl.v]
puts "ARTIX7_OOC_DONE"
