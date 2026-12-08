# 第76号 Artix-7 xc7a100tcsg324-1 全芯片整机综合脚本（hrg_five_wa_top v2, USE_SERIAL_CORE=1）
set rtl_dir [lindex $argv 0]
set out_dir [lindex $argv 1]

read_verilog [file join $rtl_dir hrg_dac_def12_q12.v]
read_verilog [file join $rtl_dir hrg_def12_drive.v]
read_verilog [file join $rtl_dir hrg_five_digital.v]
read_verilog [file join $rtl_dir hrg_five_tdm_core.v]
read_verilog [file join $rtl_dir hrg_obs_split_q24.v]
read_verilog [file join $rtl_dir hrg_five_wa_top.v]

synth_design -top hrg_five_wa_top -part xc7a100tcsg324-1 -mode out_of_context -generic USE_SERIAL_CORE=1
create_clock -name clk -period 183.824 [get_ports clk]
report_utilization -file [file join $out_dir wa_top76_util.rpt]
report_utilization -hierarchical -file [file join $out_dir wa_top76_hier.rpt]
report_timing_summary -file [file join $out_dir wa_top76_timing.rpt]
exit
