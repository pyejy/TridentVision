# _outprobe.tcl — 推理输出区与 s_top 取证
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 150
puts "DT pc: [rrd pc]"
puts "DT s_top(0xE210):     [mrd -force 0x0000E210 8]"
puts "DT OUT(0x8C200000):   [mrd -force 0x8C200000 16]"
puts "DT dets5:             [mrd -force 0x88000004 10]"
puts "DT dets_valid/bank:   [mrd -force 0x0000EB8C 2]"
puts "DT SCRATCH[4]:        [mrd -force 0x8C300010 1]"
puts "DT PCAM0:             [mrd -force 0x44000000 4]"
puts "DT done"
catch {rst -processor}
exit
