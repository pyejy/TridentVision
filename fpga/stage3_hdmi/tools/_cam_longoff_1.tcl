# _cam_longoff_1.tcl — 武装看门狗 timeout=1 + 继电器断电（长断电第一拍）
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
mwr -force 0x44A0008C 1
after 300
mwr -force 0x44A00044 2
puts "LONGOFF: wd=1 armed, relay OFF at [clock format [clock seconds] -format {%H:%M:%S}]"
exit
