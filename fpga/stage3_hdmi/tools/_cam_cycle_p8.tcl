# _cam_cycle_p8.tcl — 相机断电循环+boot 等待+双探针（POLFIX 统一：off=写2 / on=写3，低有效）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x44A00044 2
puts "CAMCYCLE: off(写2, pin=1), wait 10s..."
after 10000
mwr -force 0x44A00044 3
puts "CAMCYCLE: on(写3, pin=0), wait 90s boot+GVCP reinit..."
after 90000
puts "probe1: S1_frm=[mrd -force 0x8C300004] DBG48=[mrd -force 0x44A00048]"
after 4000
puts "probe2: S1_frm=[mrd -force 0x8C300004] DBG48=[mrd -force 0x44A00048]"
exit
