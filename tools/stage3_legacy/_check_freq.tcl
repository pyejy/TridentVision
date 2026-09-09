open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_bd_design [get_files *.bd]
puts "FREQCHK: uartlite s_axi_aclk FREQ_HZ = [get_property CONFIG.FREQ_HZ [get_bd_pins axi_uartlite_0/s_axi_aclk]]"
puts "FREQCHK: MB Clk FREQ_HZ = [get_property CONFIG.FREQ_HZ [get_bd_pins microblaze_0/Clk]]"
puts "FREQCHK: smc aclk FREQ_HZ = [get_property CONFIG.FREQ_HZ [get_bd_pins axi_smc/aclk]]"
puts "FREQCHK: smc aclk1 FREQ_HZ = [get_property CONFIG.FREQ_HZ [get_bd_pins axi_smc/aclk1]]"
puts "FREQCHK: M_AXI_CFG port FREQ = [get_property CONFIG.FREQ_HZ [get_bd_intf_ports M_AXI_CFG]]"
puts "FREQCHK: S_AXI_ENGINE port FREQ = [get_property CONFIG.FREQ_HZ [get_bd_intf_ports S_AXI_ENGINE]]"
close_project
exit
