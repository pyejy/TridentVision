# _pfprobe.tcl — pool_feed/crop 引擎硅上状态取证 ×3 采样
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc rd1 {a} {
    if {[catch {mrd -force $a 1} r]} { return "ERR" }
    scan [lindex $r 1] "%x" v
    return [format "0x%08x" $v]
}
for {set i 1} {$i <= 3} {incr i} {
    puts "PF$i CTRL=[rd1 0x44A20000] BANK=[rd1 0x44A20004] OY=[rd1 0x44A20014] CYC=[rd1 0x44A20018]"
    after 700
}
puts "PF crop_active: [rd1 0x0000E764]"
puts "PF crop_oy(fw): [rd1 0x0000E76C]"
puts "PF SCR4: [rd1 0x8C300010] SCR7: [rd1 0x8C30001C] SCR11: [rd1 0x8C30002C]"
puts "PF done"
exit
