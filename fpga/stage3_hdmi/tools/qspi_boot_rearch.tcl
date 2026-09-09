# qspi_boot_rearch.tcl — REARCH QSPI 自启演练：boot_hw_device 脉冲 PROGRAM_B（从 flash 重配）
open_hw_manager
connect_hw_server -url TCP:127.0.0.1:3121
open_hw_target
current_hw_device [lindex [get_hw_devices xc7k325t_0] 0]
refresh_hw_device -update_hw_probes false [current_hw_device]
puts "BOOT_REARCH: issuing boot_hw_device（FPGA 将从 QSPI flash 重新配置）[clock seconds]"
boot_hw_device [current_hw_device]
puts "BOOT_REARCH: issued [clock seconds]"
after 3000
refresh_hw_device [current_hw_device]
puts "BOOT_REARCH: done_status=[get_property REGISTER.IR.BIT5_DONE [lindex [get_hw_devices xc7k325t_0] 0]]"
close_hw_target
exit 0
