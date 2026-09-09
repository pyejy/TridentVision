open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_bd_design [get_files *.bd]
puts "ADDRCHK: == MB Data 地址空间的段 =="
foreach seg [get_bd_addr_segs -of_objects [get_bd_addr_spaces microblaze_0/Data]] {
    puts "ADDRCHK: $seg offset=[get_property OFFSET $seg] range=[get_property RANGE $seg]"
}
puts "ADDRCHK: == uartlite S_AXI 接口属性 =="
puts "ADDRCHK: uartlite PROTOCOL=[get_property CONFIG.PROTOCOL [get_bd_cells axi_uartlite_0]]"
puts "ADDRCHK: M02 PROTOCOL=[get_property CONFIG.PROTOCOL [get_bd_intf_pins axi_smc/M02_AXI]]"
puts "ADDRCHK: uartlite interrupt 连接=[get_bd_nets -quiet -of_objects [get_bd_pins axi_uartlite_0/interrupt]]"
close_project
exit
