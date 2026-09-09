# lic_stub_probe.tcl — 桩卡死现场取证：标记区 + PC + 状态
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300
puts "PROBE_STATE=[state]"
puts "PROBE_PC=[rrd pc]"
puts "PROBE_MARKS=[mrd -force 0x00007800 4]"
# 再读 license STATUS 看总线是否还活着
catch {puts "PROBE_STATUS=[mrd 0x44A00200]"} e
if {[info exists e] && $e ne ""} { puts "PROBE_STATUS=ERR" }
exit
