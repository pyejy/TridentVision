# qspi_probe.tcl — flash 烧写前置探针：器件库全列表 + create_hw_cfgmem 单步错误捕获
open_hw_manager
connect_hw_server -url TCP:127.0.0.1:3121
open_hw_target
current_hw_device [lindex [get_hw_devices xc7k325t_0] 0]
refresh_hw_device -update_hw_probes false [current_hw_device]
puts "PROBE_DEV: [current_hw_device]"
puts "PROBE_PARTS_MX: [get_cfgmem_parts *mx25l*]"
puts "PROBE_PARTS_25645: [get_cfgmem_parts *25645*]"
puts "PROBE_PARTS_256g: [get_cfgmem_parts *mx25l256g*]"
foreach cand {mx25l25645g-spi-x1_x2_x4 mx25l256g-spi-x1_x2_x4 mx25l25673g-spi-x1_x2_x4} {
    set p [get_cfgmem_parts $cand]
    puts "PROBE_TRY $cand -> [$p]"
    if {[llength $p] > 0} {
        if {[catch {create_hw_cfgmem -hw_device [current_hw_device] -mem_dev [lindex $p 0]} err]} {
            puts "PROBE_CREATE_FAIL $cand: $err"
        } else {
            puts "PROBE_CREATE_OK $cand"
            set cm [get_property PROGRAM.HW_CFGMEM [current_hw_device]]
            puts "PROBE_CM: $cm"
            break
        }
    }
}
close_hw_target
exit 0
