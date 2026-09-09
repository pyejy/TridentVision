open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_bd_design [get_files *.bd]
puts "RSTCHK: uart aresetn net = [get_bd_nets -of_objects [get_bd_pins axi_uartlite_0/s_axi_aresetn]]"
puts "RSTCHK: uart aclk net = [get_bd_nets -of_objects [get_bd_pins axi_uartlite_0/s_axi_aclk]]"
set rn [get_bd_nets -of_objects [get_bd_pins axi_uartlite_0/s_axi_aresetn]]
puts "RSTCHK: 该 net 全部负载 = [get_bd_pins -of_objects [get_bd_nets $rn]] ; [get_bd_ports -of_objects [get_bd_nets $rn]]"
puts "RSTCHK: psr peripheral_aresetn 负载 = [get_bd_pins -of_objects [get_bd_nets -of_objects [get_bd_pins proc_sys_reset_0/peripheral_aresetn]]]"
puts "RSTCHK: psr interconnect_aresetn 负载 = [get_bd_pins -of_objects [get_bd_nets -of_objects [get_bd_pins proc_sys_reset_0/interconnect_aresetn]]]"
puts "RSTCHK: psr slowest_sync_clk = [get_bd_nets -of_objects [get_bd_pins proc_sys_reset_0/slowest_sync_clk]]"
puts "RSTCHK: psr aux_reset_in = [get_bd_nets -quiet -of_objects [get_bd_pins proc_sys_reset_0/aux_reset_in]]"
puts "RSTCHK: uart C_BAUDRATE=[get_property CONFIG.C_BAUDRATE [get_bd_cells axi_uartlite_0]]"
close_project
exit
