open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "tv3h.xpr"]]
open_bd_design [file normalize [file join [file dirname [info script]] ".." "vivado" "tv3h.srcs" "sources_1" "bd" "tv3h_bd" "tv3h_bd.bd"]]
puts "S02FIX: 改前 pin FREQ=[get_property CONFIG.FREQ_HZ [get_bd_intf_pins axi_smc/S02_AXI]] CLKDOM=[get_property CONFIG.CLK_DOMAIN [get_bd_intf_pins axi_smc/S02_AXI]]"
set_property CONFIG.FREQ_HZ 200000000 [get_bd_intf_pins axi_smc/S02_AXI]
puts "S02FIX: pin FREQ 设后读回=[get_property CONFIG.FREQ_HZ [get_bd_intf_pins axi_smc/S02_AXI]]"
set_property CONFIG.CLK_DOMAIN tv3h_bd_mig_7series_0_0_ui_clk [get_bd_intf_pins axi_smc/S02_AXI]
puts "S02FIX: pin CLKDOM 设后读回=[get_property CONFIG.CLK_DOMAIN [get_bd_intf_pins axi_smc/S02_AXI]]"
if {[catch {validate_bd_design} msg]} { puts "S02FIX: VALIDATE: $msg" } else { puts "S02FIX: VALIDATE OK" }
close_project
exit
