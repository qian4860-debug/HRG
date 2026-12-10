# 第80号单芯片整机 Artix-7 (xc7a100tcsg324-1) OOC 综合、布局布线与 DRC 核验脚本
# 目标：验证第80号同步复位 BRAM 控制改造彻底消除 REQP-1839 (RAMB36) 与 REQP-1840 (RAMB18) 告警 (40 -> 0)，
#       并在 183.824 ns (5.44 MHz) 约束下保持 0 布线错误、WNS > +65 ns、WHS > 0 ns。
set rtl [lindex $argv 0]
set out [lindex $argv 1]
set_param general.maxThreads 4
foreach f {hrg_dac_def12_q12 hrg_def12_drive hrg_five_digital hrg_five_tdm_core hrg_obs_split_q24 hrg_five_wa_top} {
    read_verilog [file join $rtl $f.v]
}
synth_design -top hrg_five_wa_top -part xc7a100tcsg324-1 -mode out_of_context -generic USE_SERIAL_CORE=1
create_clock -name clk -period 183.824 [get_ports clk]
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
puts "OOC80_REPORTS_DONE"
exit
