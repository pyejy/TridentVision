# qspi_prog.tcl — §34：烧写 QSPI Flash（MX25L25645G）并 boot_hw_device 首启验证
# 注意：烧写过程 FPGA 当前配置被烧写辅助设计接管（相机供电中断属预期）；
# 末尾 boot_hw_device 脉冲 PROGRAM_B，按板级 M[2:0] 从 Flash 重新配置=上电配置全路径演练。
open_hw_manager
connect_hw_server -url TCP:127.0.0.1:3121
open_hw_target
current_hw_device [lindex [get_hw_devices xc7k325t_0] 0]
refresh_hw_device -update_hw_probes false [current_hw_device]

set parts [get_cfgmem_parts -of_object [current_hw_device] *mx25l256*]
puts "CFGMEM_PARTS_CANDIDATES: $parts"
set mem [lindex $parts 0]
puts "CFGMEM_PART_SELECTED: $mem"
create_hw_cfgmem -hw_device [current_hw_device] -mem_dev $mem
set cm [get_property PROGRAM.HW_CFGMEM [current_hw_device]]
set_property PROGRAM.ADDRESS_RANGE {use_file} $cm
set mcs [file normalize [file join [file dirname [info script]] ".." "bit_release" "stage3_hdmi_top_rr3_qspi.mcs"]]
puts "MCS_FILE: $mcs exists=[file exists $mcs]"
set_property PROGRAM.FILES [list $mcs] $cm
set_property PROGRAM.PRM_FILE {} $cm
set_property PROGRAM.UNUSED_PIN_TERMINATION {pull-none} $cm
set_property PROGRAM.BLANK_CHECK 0 $cm
set_property PROGRAM.ERASE 1 $cm
set_property PROGRAM.CFG_PROGRAM 1 $cm
set_property PROGRAM.VERIFY 1 $cm
set_property PROGRAM.CHECKSUM 0 $cm
puts "PROG_START"
program_hw_cfgmem -hw_cfgmem $cm
puts "PROG_DONE"
refresh_hw_device [current_hw_device]
puts "BOOT_HW_DEVICE"
boot_hw_device [current_hw_device]
puts "BOOT_ISSUED"
close_hw_target
exit 0
