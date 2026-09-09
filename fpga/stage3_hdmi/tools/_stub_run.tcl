# _stub_run.tcl — 跑 MB 读路径测试桩并回读 LMB 结果区（16 字）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub_mbrd.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "STUB: rst -processor + dow..."
rst -processor
after 300
dow $STUB
puts "STUB: con 500ms..."
con
after 500
catch {stop}
after 200
puts "STUB: PC = [rrd pc]（应停在 0x705c 附近环）"
puts "STUB: 结果区 0x7800[16]:"
puts "STUB: [mrd -force 0x00007800 16]"
con
after 200
exit
