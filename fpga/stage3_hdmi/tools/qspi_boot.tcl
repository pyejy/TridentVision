# qspi_boot.tcl — §34：JTAG 触发从 Flash 重新配置（PROGRAM_B 脉冲，等效上电配置路径）
open_hw_manager
connect_hw_server -url TCP:127.0.0.1:3121
open_hw_target
current_hw_device [lindex [get_hw_devices xc7k325t_0] 0]
refresh_hw_device [current_hw_device]
puts "BOOT_TRIGGER_T0=[clock seconds]"
boot_hw_device [current_hw_device]
puts "BOOT_ISSUED"
close_hw_target
exit 0
