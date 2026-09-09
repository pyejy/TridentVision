# boot_observe.tcl — QSPI 自启后观测：TF_STAT / MB PC / 关键 DDR 字
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "OBS: TF_STAT=[lindex [mrd -force 0x44A00090 1] 1]"
set pc "?"
catch { set pc [lindex [rrd pc] 1] }
puts "OBS: MB_PC=$pc"
puts "OBS: RLE首字=[lindex [mrd -force 0x8A300000 1] 1]"
puts "OBS: 权重首字=[lindex [mrd -force 0x80080000 1] 1]"
puts "OBS: SCRATCH0=[lindex [mrd -force 0x8C300000 1] 1] S7=[lindex [mrd -force 0x8C30001C 1] 1]"
exit
