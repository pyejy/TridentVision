open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_bd_design [get_files *.bd]
foreach p {S_AXI_ENGINE M_AXI_CFG} {
    puts "CLKCHK: $p CLK_DOMAIN=[get_property CONFIG.CLK_DOMAIN [get_bd_intf_ports $p]] FREQ=[get_property CONFIG.FREQ_HZ [get_bd_intf_ports $p]]"
}
puts "CLKCHK: smc S01 CLK_DOMAIN=[get_property CONFIG.CLK_DOMAIN [get_bd_intf_pins axi_smc/S01_AXI]]"
puts "CLKCHK: smc S02 exists? [llength [get_bd_intf_pins -quiet axi_smc/S02_AXI]]"
close_project
