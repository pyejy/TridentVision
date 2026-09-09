# _lmb_ck.tcl — 运行时 LMB 内容核查：fw job 表 jid58/jid108 + g_infer_cnt + 关键代码段
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "LMB: jid58 entry @0xB0A8 (15字):"
for {set i 0} {$i < 15} {incr i} {
    set a [format "0x%08X" [expr 0xB0A8 + 4*$i]]
    puts "LMB: $a = [lindex [mrd -force $a 1] 1]"
}
puts "LMB: jid108 entry @0xBC60 (15字):"
for {set i 0} {$i < 15} {incr i} {
    set a [format "0x%08X" [expr 0xBC60 + 4*$i]]
    puts "LMB: $a = [lindex [mrd -force $a 1] 1]"
}
puts "LMB: g_infer_cnt @0x8802FB80 = [mrd -force 0x8802FB80 1]"
con
after 200
exit
