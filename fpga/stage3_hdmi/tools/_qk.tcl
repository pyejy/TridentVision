# _qk.tcl — 快速健康采样：SCRATCH[0..3] + PC + TF_STAT（不 rst，保持 MB 运行）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "QK SCR0..3: [mrd -force 0x8C300000 4]"
puts "QK ndet/shown: [mrd -force 0x8C300008 2]"
puts "QK TF_STAT: [mrd -force 0x44A00090 1]"
puts "QK DBG48: [mrd -force 0x44A00048 1]"
catch {stop}
after 100
puts "QK pc: [rrd pc]"
catch {con}
after 100
exit
