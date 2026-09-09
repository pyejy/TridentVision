# poll_fps.tcl — M5b fps 双采样：读 SCRATCH 两轮（间隔由调用方 sleep）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "FPSPOLL: [mrd -force 0x8C300000 8]"
con
exit
