# clear_scratch_rearch.tcl — 清 SCRATCH 页（除 JTAG bisect 残留）+ 处理器复位重跑
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x8C300000 0 40
puts "CLR: SCRATCH 页 40 字已清零，读回 [lindex [mrd -force 0x8C30001C 1] 1]（[7] 应 0）"
rst -processor
after 100
con
puts "CLR: 处理器已复位并继续运行"
exit
