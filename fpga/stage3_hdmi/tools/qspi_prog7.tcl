# qspi_prog2.tcl — §34 flash 烧写 v7 先blank再烧：stderr 保留 + 逐步 catch + cfgmem 属性诊断
open_hw_manager
connect_hw_server -url TCP:127.0.0.1:3121
open_hw_target
current_hw_device [lindex [get_hw_devices xc7k325t_0] 0]
refresh_hw_device -update_hw_probes false [current_hw_device]
puts "P2_DEV: [current_hw_device]"
puts "P2_BLANKING_VIA_BOOT_FROM_EMPTY_FLASH"
catch {boot_hw_device [current_hw_device]} berr
puts "P2_BOOT_ATTEMPT: $berr"
after 3000
refresh_hw_device [current_hw_device]

set mem [lindex [get_cfgmem_parts {mx25l25673g-spi-x1_x2_x4}] 0]
puts "P2_MEM: $mem"
if {[catch {create_hw_cfgmem -hw_device [current_hw_device] -mem_dev $mem} err]} {
    puts "P2_CREATE_FAIL: $err"
    exit 1
}
puts "P2_CREATE_OK"
refresh_hw_device [current_hw_device]
set cm [get_property PROGRAM.HW_CFGMEM [current_hw_device]]
puts "P2_CM: $cm"
catch {puts "P2_CM_STATE: [get_property STATE $cm]"}
catch {puts "P2_CM_MFG: [get_property MFG_CODE $cm] / MEM_CODE: [get_property MEM_CODE $cm] / DENSITY: [get_property DENSITY $cm]"}

set mcs [file normalize [file join [file dirname [info script]] ".." "bit_release" "stage3_hdmi_top_rr3_qspi.mcs"]]
foreach {k v} [list PROGRAM.ADDRESS_RANGE {use_file} PROGRAM.FILES [list $mcs] PROGRAM.PRM_FILE {} PROGRAM.UNUSED_PIN_TERMINATION {pull-none} PROGRAM.BLANK_CHECK 0 PROGRAM.ERASE 1 PROGRAM.CFG_PROGRAM 1 PROGRAM.VERIFY 1 PROGRAM.CHECKSUM 0] {
    if {[catch {set_property $k $v $cm} err]} { puts "P2_SETPROP_FAIL $k: $err" }
}
puts "P2_PROPS_SET"
catch {report_property $cm}
puts "P2_PROG_START"
if {[catch {program_hw_cfgmem -hw_cfgmem $cm} err]} {
    puts "P2_PROG_FAIL: $err"
    exit 1
}
puts "P2_PROG_DONE"
refresh_hw_device [current_hw_device]
puts "P2_BOOT"
boot_hw_device [current_hw_device]
puts "P2_BOOT_ISSUED"
close_hw_target
exit 0
