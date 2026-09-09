# lic_force_wr.tcl — mwr -force 直写 license KEY 验证（先例写外设全带 -force）
proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
puts "FW_START [clock format [clock seconds] -format {%H:%M:%S}]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
if {[catch {set v [rd32 0x44A00200]; puts [format "FW_STATUS_PRE=0x%08X" $v]} e]} {
    puts "FW_STATUS_PRE=ERR: $e"
}
# 错误 key 反例：KEY2 = 0xB5A69788
foreach {a v} {0x44A00210 0xF0E1D2C3  0x44A00214 0xB4A59687  0x44A00218 0xB5A69788} {
    if {[catch {mwr -force $a $v; puts [format "FW_WR %s=%s done" $a $v]} e]} {
        puts [format "FW_WR %s=%s STALL: %s" $a $v [lindex [split $e \n] 0]]
    }
}
after 300
if {[catch {set v [rd32 0x44A00200]; puts [format "FW_STATUS_WRONGKEY=0x%08X" $v]} e]} {
    puts "FW_STATUS_WRONGKEY=ERR: $e"
}
puts "FW_DONE"
exit
