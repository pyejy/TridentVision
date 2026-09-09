# p6_cam_cycle.tcl — 低有效语义相机断电重启（断电窗口应 ping 100% 丢包）
# 写 1 = pin=1 断电；写 3 = pin=0 供电（低有效实锤，burn_b14 同款）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x44A00044 1
puts "P6C: 已断电（reg=1, pin=1），等 12s（铁律 >=10s）..."
after 12000
mwr -force 0x44A00044 3
puts "P6C: 已复电（reg=3, pin=0 低有效供电），相机 boot 中"
after 500
puts "P6C: cam_pwr 读回 = [mrd -force 0x44A00044 1]"
puts "P6C: DONE"
exit
