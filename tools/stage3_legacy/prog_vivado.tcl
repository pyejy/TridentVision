open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target
set dev [lindex [get_hw_devices xc7k325t*] 0]
current_hw_device $dev
refresh_hw_device $dev
puts "PROG: 编程前 ILA_COUNT=[llength [get_hw_ilas -quiet -of_objects $dev]]"
set_property PROGRAM.FILE {C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3/vivado/TridentVision_stage3.runs/impl_1/stage3_top.bit} $dev
program_hw_devices $dev
puts "PROG: 编程完成"
refresh_hw_device $dev
puts "PROG: 编程后 ILA_COUNT=[llength [get_hw_ilas -quiet -of_objects $dev]]"
close_hw_target
disconnect_hw_server
close_hw_manager
exit
