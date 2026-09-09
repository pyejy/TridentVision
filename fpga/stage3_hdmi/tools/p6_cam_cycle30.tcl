# p6_cam_cycle30.tcl — 30s 长窗口断电（排除残余放电不足）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x44A00044 1
puts "P6C30: 已断电（reg=1, pin=1），等 30s..."
after 30000
mwr -force 0x44A00044 3
puts "P6C30: 已复电（reg=3, pin=0），相机 boot 中"
after 500
puts "P6C30: cam_pwr 读回 = [mrd -force 0x44A00044 1]"
puts "P6C30: DONE"
exit
