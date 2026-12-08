# Artix-7 xc7a100tcsg324-1 独立综合脚本（对比第72号同一器件与 5.44 MHz 时钟约束）
set rtl_dir [lindex $argv 0]
set out_dir [lindex $argv 1]

read_verilog [file join $rtl_dir hrg_obs_split_q24.v]
synth_design -top hrg_obs_split_q24 -part xc7a100tcsg324-1 -mode out_of_context
create_clock -name clk -period 183.824 [get_ports clk]
report_utilization -file [file join $out_dir obs74_util.rpt]
report_timing_summary -file [file join $out_dir obs74_timing.rpt]
exit
