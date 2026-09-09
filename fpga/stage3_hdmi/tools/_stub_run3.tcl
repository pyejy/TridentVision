# _stub_run3.tcl — dow 小端桩 + 密采 PC×12 + 全部结果
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub_mbrd.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -processor
after 300
dow $STUB
puts "S3: 0x7000[4] = [mrd -force 0x00007000 4]"
puts "S3: PC0 = [rrd pc]"
con
for {set i 0} {$i < 12} {incr i} {
    after 100
    catch {stop}
    puts "S3: t$i PC = [rrd pc]"
    con
}
after 200
catch {stop}
puts "S3: 结果 0x7800[16] = [mrd -force 0x00007800 16]"
con
after 200
exit
