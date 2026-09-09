open_hw_manager
connect_hw_server -allow_non_jtag
open_hw_target
set dev [lindex [get_hw_devices xc7k325t*] 0]
current_hw_device $dev
refresh_hw_device $dev
set ilas [get_hw_ilas -quiet -of_objects $dev]
puts "CHK: ILA_COUNT=[llength $ilas]"
foreach i $ilas { puts "CHK: ILA=$i" }
close_hw_target
disconnect_hw_server
close_hw_manager
exit
