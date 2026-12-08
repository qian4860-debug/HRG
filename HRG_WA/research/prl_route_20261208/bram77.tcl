# 独立候选只考核同步表与误差反馈，按每样本三个高速拍设置时钟。不等同整机资源。
read_verilog hrg_dac_def12_bram.v
synth_design -top hrg_dac_def12_bram -part xc7a100tcsg324-1 -mode out_of_context
create_clock -name clk -period 61.274 [get_ports clk]
report_utilization -file bram_util.rpt
report_timing_summary -file bram_timing.rpt
exit
