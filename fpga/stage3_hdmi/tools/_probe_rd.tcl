# _probe_rd.tcl — 运行 probe_rd.elf 并回收 SCRATCH[40..111] 探针数据
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "probe_rd.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
# 清零探针窗口 + 完成标记位（便于区分"没写"与"写成垃圾"）
for {set i 40} {$i <= 111} {incr i} {
    mwr -force [format "0x%08X" [expr 0x8C300000 + 4*$i]] 0xCCCCCCCC
}
mwr -force 0x8C300FFC 0x0
puts "PRB: dow probe_rd.elf（零 rst）..."
dow $ELF
puts "PRB: PC0 = [rrd pc]"
con
after 2000
catch {stop}
after 200
puts "PRB: PC = [rrd pc]"
puts "PRB: MARK(0x8C300FFC) = [mrd -force 0x8C300FFC 1]（exp DEADBEEF）"
for {set i 40} {$i <= 111} {incr i} {
    set a [format "0x%08X" [expr 0x8C300000 + 4*$i]]
    puts "PRB: S\[$i\] $a = [lindex [mrd -force $a 1] 1]"
}
puts "PRB: MDM 视角 0x8F000000[8]（exp A5A50000..A5A50007）:"
for {set i 0} {$i < 8} {incr i} {
    set a [format "0x%08X" [expr 0x8F000000 + 4*$i]]
    puts "PRB: $a = [lindex [mrd -force $a 1] 1]"
}
con
after 200
exit
