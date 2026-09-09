open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_bd_design [get_files *.bd]
foreach p {S00_AXI S01_AXI M00_AXI M01_AXI M02_AXI} {
    puts "CLKCHK: smc/$p CLK_DOMAIN=[get_property CONFIG.CLK_DOMAIN [get_bd_intf_pins axi_smc/$p]]"
}
foreach p {aclk aclk1} {
    puts "CLKCHK: smc/$p 连接=[get_bd_nets -of_objects [get_bd_pins axi_smc/$p]]"
}
puts "CLKCHK: MB Clk 连接=[get_bd_nets -of_objects [get_bd_pins microblaze_0/Clk]]"
puts "CLKCHK: MIG ui_clk 连接=[get_bd_nets -of_objects [get_bd_pins mig_7series_0/ui_clk]]"
puts "CLKCHK: clk_wiz_0 clk_out1 freq=[get_property CONFIG.CLKOUT1_REQUESTED_OUT_FREQ [get_bd_cells clk_wiz_0]]"
exit
