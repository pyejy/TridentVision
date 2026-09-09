connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "CYCLE: 相机断电（reg44=2）..."
mwr -force 0x44A00044 2
after 15000
puts "CYCLE: 相机上电（reg44=3），等启动..."
mwr -force 0x44A00044 3
after 20000
puts "DBG48 t+20s = [lindex [mrd -force 0x44A00048 1] 1]"
after 10000
puts "DBG48 t+30s = [lindex [mrd -force 0x44A00048 1] 1]"
after 10000
puts "DBG48 t+40s = [lindex [mrd -force 0x44A00048 1] 1] infer=[lindex [mrd -force 0x8C300000 1] 1]"
exit
