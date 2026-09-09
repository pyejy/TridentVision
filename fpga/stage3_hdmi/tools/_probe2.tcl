# _probe2.tcl — 运行 probe2.elf，回收 S[40..68]
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "probe2.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
for {set i 40} {$i <= 68} {incr i} {
    mwr -force [format "0x%08X" [expr 0x8C300000 + 4*$i]] 0xCCCCCCCC
}
mwr -force 0x8C300FFC 0x0
puts "P2: dow probe2.elf（零 rst）..."
dow $ELF
con
after 1500
catch {stop}
after 200
puts "P2: MARK = [mrd -force 0x8C300FFC 1]（exp DEADBEEF）"
for {set i 40} {$i <= 68} {incr i} {
    set a [format "0x%08X" [expr 0x8C300000 + 4*$i]]
    puts "P2: S\[$i\] = [lindex [mrd -force $a 1] 1]"
}
con
after 200
exit
