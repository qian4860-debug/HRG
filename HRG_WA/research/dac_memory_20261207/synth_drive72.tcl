# 只综合新增驱动支路。选择通用Artix-7作为资源比较点，不指定实物板卡。
# 参数为RTL目录、工作目录。所有日志、报告和中间缓存均在工作目录内。
set rtl [file normalize [lindex $argv 0]]
set out [file normalize [lindex $argv 1]]
cd $out
set_param general.maxThreads 4
read_verilog [list [file join $rtl hrg_dac_def12_q12.v] [file join $rtl hrg_def12_drive.v]]
synth_design -top hrg_def12_drive -part xc7a100tcsg324-1 -mode out_of_context
create_clock -period 183.823529 -name clk [get_ports clk]
report_utilization -file drive72_util.rpt
report_timing_summary -file drive72_timing.rpt
# 导出稳定字段，避免提交本机目录、临时工程名或许可信息。
set f [open drive72_cells.txt w]
foreach kind {LUT1 LUT2 LUT3 LUT4 LUT5 LUT6 FDRE FDCE FDSE FDPE DSP48E1 RAMB18E1 RAMB36E1 RAM32M RAM64M RAM64X1D RAM128X1D RAM256X1D} {
    puts $f "$kind [llength [get_cells -hier -filter "REF_NAME == $kind"]]"
}
puts $f "slack_ns [get_property SLACK [get_timing_paths -max_paths 1]]"
close $f
puts "DRIVE72_SYNTH_PASS"
exit
