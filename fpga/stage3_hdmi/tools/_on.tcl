connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x44A00044 3
puts "on 写入完成"
exit
