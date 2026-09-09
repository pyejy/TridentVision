create_project tmp_ila ./_tmp_ila -part xc7k325tffg676-2 -force
create_bd_design bd1
create_bd_cell -type ip -vlnv xilinx.com:ip:ila:6.2 ila_0
puts "=== ila:6.2 参数 ==="
foreach p [lsort [list_property [get_bd_cells ila_0] CONFIG.*]] {
    puts "$p = [get_property $p [get_bd_cells ila_0]]"
}
puts "=== 设置后 ==="
set_property -dict [list CONFIG.C_NUM_OF_PROBES {3} CONFIG.C_PROBE0_WIDTH {1} CONFIG.C_PROBE1_WIDTH {1} CONFIG.C_PROBE2_WIDTH {1} CONFIG.C_DATA_DEPTH {2048}] [get_bd_cells ila_0]
puts "C_NUM_OF_PROBES = [get_property CONFIG.C_NUM_OF_PROBES [get_bd_cells ila_0]]"
puts "PINS: [lsort [get_bd_pins ila_0/*]]"
exit
