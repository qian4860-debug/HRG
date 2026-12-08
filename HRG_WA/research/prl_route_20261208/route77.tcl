# 第77号只评估串行整机内部时序。没有实板引脚、板外器件输入输出延迟及翻转活动文件。
set rtl [lindex $argv 0]
set out [lindex $argv 1]
set_param general.maxThreads 4
foreach f {hrg_dac_def12_q12 hrg_def12_drive hrg_five_digital hrg_five_tdm_core hrg_obs_split_q24 hrg_five_wa_top} {
    read_verilog [file join $rtl $f.v]
}
synth_design -top hrg_five_wa_top -part xc7a100tcsg324-1 -mode out_of_context -generic USE_SERIAL_CORE=1
create_clock -name clk -period 183.824 [get_ports clk]
# 同一时钟下比较综合与布线。保留未约束端口统计，不对外部路径伪造延迟或设置假路径。
report_utilization -file $out/synth_util.rpt
report_timing_summary -file $out/synth_timing.rpt
opt_design
place_design
route_design
report_route_status -file $out/route_status.rpt
report_utilization -file $out/route_util.rpt
report_utilization -hierarchical -file $out/route_hier.rpt
report_timing_summary -delay_type min_max -report_unconstrained -file $out/route_timing.rpt
report_drc -file $out/route_drc.rpt
check_timing -verbose -file $out/coverage.rpt
report_power -file $out/power.rpt
set fp [open $out/slack.txt w]
foreach d {max min} {
    set p [lindex [get_timing_paths -delay_type $d -max_paths 1] 0]
    puts $fp "$d [get_property SLACK $p] [get_property STARTPOINT_PIN $p] [get_property ENDPOINT_PIN $p]"
}
close $fp
puts "OOC77_REPORTS_DONE"
exit
