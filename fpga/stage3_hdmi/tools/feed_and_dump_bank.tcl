# feed_and_dump_bank.tcl — 灌 person 图 → 等帧 → 抓三 bank（验证画框戳入显示链路）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set INP  [file normalize [file join $ROOT ".." "cam_test" "multi_input.bin"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x8C30001C 0x4
mwr -force -bin -file $INP 0x80000000 73728
puts "FDB: 输入已灌，等待 3 帧让 stamp 生效"
con
after 2500
catch {stop}
after 200
puts "FDB: ndet/shown = [lindex [mrd -force 0x8C300008 1] 1] / [lindex [mrd -force 0x8C30000C 1] 1]"
foreach b {0 1 2} {
    set addr [expr {0x8C000000 + $b*0x100000}]
    mrd -force -bin -file [file join $ROOT "dumps" "stamp_bank$b.bin"] $addr 153600
    puts "FDB: bank$b 已抓"
}
mwr -force 0x8C30001C 0x0
puts "FDB: 恢复实时"
con
exit
