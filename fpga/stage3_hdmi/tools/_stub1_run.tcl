# _stub1_run.tcl — 单读桩: 清结果区 → dow → 分段等待看标记出现时刻
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub1.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x00007800 0x0
mwr -force 0x00007804 0x0
mwr -force 0x00007808 0x0
rst -processor
after 300
dow $STUB
puts "S1: PC0 = [rrd pc]"
con
for {set i 1} {$i <= 10} {incr i} {
    after 200
    catch {stop}
    puts "S1: t=${i}00ms PC=[rrd pc] R=[mrd -force 0x00007800 4]"
    con
}
con
after 200
exit
