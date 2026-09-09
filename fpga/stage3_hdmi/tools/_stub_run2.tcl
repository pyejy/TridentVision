# _stub_run2.tcl — rst 后立即 dow + 验证落盘/PC + 必要时手动置 PC
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub_mbrd.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -processor
after 300
puts "S2: dow..."
dow $STUB
puts "S2: 0x7000[8] = [mrd -force 0x00007000 8]"
puts "S2: dow 后 PC = [rrd pc]"
catch {wrr pc 0x7000} e1
puts "S2: wrr pc => $e1 ; PC = [rrd pc]"
puts "S2: con 400ms..."
con
after 400
catch {stop}
after 200
puts "S2: PC = [rrd pc]"
puts "S2: 结果 0x7800[16]:"
puts "S2: [mrd -force 0x00007800 16]"
con
after 200
exit
