# p6_alive.tcl — P6 烧板后判活 + 水位佐证
# 读：DBG48(0x44A00048) 双采样（[25:17]g2d行计数应走）、tick_acc(0x8C300020) 双采样、
#     FIFO 水位(0x44A00084 应封顶 ~1968 而非旧 2038)、lost(0x44A00010 应 0)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "P6A: DBG48#1 = [mrd -force 0x44A00048 1]"
puts "P6A: TICK#1  = [mrd -force 0x8C300020 1]"
after 2000
puts "P6A: DBG48#2 = [mrd -force 0x44A00048 1]"
puts "P6A: TICK#2  = [mrd -force 0x8C300020 1]"
puts "P6A: FIFO水位(0x84) = [mrd -force 0x44A00084 1]"
puts "P6A: lost(0x10)     = [mrd -force 0x44A00010 1]"
puts "P6A: fr态(0x88)     = [mrd -force 0x44A00088 1]"
puts "P6A: DONE"
exit
