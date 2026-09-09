# _crop_on.tcl — 恢复 crop（SCRATCH[7]=0），fw 回到实时取流模式
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x8C30001C 0x0
puts "CROP: SCRATCH[7] = [lindex [mrd -force 0x8C30001C 1] 1]（exp 0=crop 开）"
con
after 200
puts "CROP: done"
exit
