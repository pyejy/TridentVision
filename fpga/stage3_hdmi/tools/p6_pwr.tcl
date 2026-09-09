# p6_pwr.tcl — 相机电源/GVCP 状态排查
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "P6P: cam_pwr(0x44) = [mrd -force 0x44A00044 1]   (期望 3=低有效上电)"
puts "P6P: DBG48 = [mrd -force 0x44A00048 1]"
puts "P6P: cam_4C = [mrd -force 0x44A0004C 1]"
puts "P6P: cam_50 = [mrd -force 0x44A00050 1]"
puts "P6P: gvcp_54 = [mrd -force 0x44A00054 1]"
puts "P6P: gvcp_58 = [mrd -force 0x44A00058 1]"
puts "P6P: DONE"
exit
