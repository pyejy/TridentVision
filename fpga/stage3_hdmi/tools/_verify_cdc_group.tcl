# _verify_cdc_group.tcl — 在既有 impl_1 dcp 上验证 clock_groups 对
# eth1_rxc↔clk_pll_i 的解析与切断效果（不重跑实现，分钟级）
open_project vivado/tv3h.xpr
open_run impl_1
puts "CDC_VERIFY: clk_pll_i = [get_clocks clk_pll_i]"
puts "CDC_VERIFY: eth1_rxc  = [get_clocks eth1_rxc]"
set_clock_groups -asynchronous \
    -group [get_clocks eth1_rxc] \
    -group [get_clocks clk_pll_i]
puts "CDC_VERIFY: group applied"
set r1 [report_timing -from [get_clocks clk_pll_i] -to [get_clocks eth1_rxc] \
        -max_paths 2 -delay_type max -return_string]
puts "CDC_VERIFY: pll->eth = [expr {[string trim $r1] eq {} ? {NO_PATHS_CUT} : $r1}]"
set r2 [report_timing -from [get_clocks eth1_rxc] -to [get_clocks clk_pll_i] \
        -max_paths 2 -delay_type max -return_string]
puts "CDC_VERIFY: eth->pll = [expr {[string trim $r2] eq {} ? {NO_PATHS_CUT} : $r2}]"
puts "CDC_VERIFY_DONE"
exit 0
