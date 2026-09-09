# probe_display.tcl — 显示链路活性探针：fifo 水位 + frame_reader FSM 双采样
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "DISP: t0  0x84水位=[lindex [mrd -force 0x44A00084 1] 1]  0x88帧读FSM=[lindex [mrd -force 0x44A00088 1] 1]"
after 300
puts "DISP: t1  0x84水位=[lindex [mrd -force 0x44A00084 1] 1]  0x88帧读FSM=[lindex [mrd -force 0x44A00088 1] 1]"
after 300
puts "DISP: t2  0x84水位=[lindex [mrd -force 0x44A00084 1] 1]  0x88帧读FSM=[lindex [mrd -force 0x44A00088 1] 1]"
puts "DISP: 0x48 dbg_bus=[lindex [mrd -force 0x44A00048 1] 1]"
con
exit
