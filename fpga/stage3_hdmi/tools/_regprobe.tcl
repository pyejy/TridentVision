# _regprobe.tcl — 卡死环寄存器取证：r4=源指针 r5=目的 r6=计数 r9=上限 r10/r11=块基址
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 1} {$i <= 3} {incr i} {
    catch {stop}
    after 150
    puts "REG$i pc: [catch {rrd pc} p] $p"
    puts "REG$i r4:  [catch {rrd r4} v] $v"
    puts "REG$i r5:  [catch {rrd r5} v] $v"
    puts "REG$i r6:  [catch {rrd r6} v] $v"
    puts "REG$i r9:  [catch {rrd r9} v] $v"
    puts "REG$i r10: [catch {rrd r10} v] $v"
    puts "REG$i r11: [catch {rrd r11} v] $v"
    con
    after 400
}
puts "REG done"
exit
