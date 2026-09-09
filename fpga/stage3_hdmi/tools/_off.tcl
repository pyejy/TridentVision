connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x44A00044 2
puts "off 写入完成"
exit
