# _calib.tcl - 10s calibration: SCRATCH[0]=infer [1]=frame [8]=tick_acc
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set a0 [mrd -force 0x8C300000 1]
set a1 [mrd -force 0x8C300004 1]
set a8 [mrd -force 0x8C300020 1]
after 10000
set b0 [mrd -force 0x8C300000 1]
set b1 [mrd -force 0x8C300004 1]
set b8 [mrd -force 0x8C300020 1]
scan [lindex $a0 1] %x v0
scan [lindex $a1 1] %x v1
scan [lindex $a8 1] %x v8
scan [lindex $b0 1] %x w0
scan [lindex $b1 1] %x w1
scan [lindex $b8 1] %x w8
puts "CALIB infer_dps=[expr ($w0-$v0)/10.0] cam_fps=[expr ($w1-$v1)/10.0] tick_per_s=[expr ($w8-$v8)/10.0] tick_per_camframe=[expr ($w8-$v8)/double($w1-$v1)]"
exit
