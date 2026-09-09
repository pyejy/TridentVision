connect
targets -set -filter {name =~ "*MicroBlaze #*"}
# (a) 相机帧率：4 次 DBG48 采样，间隔 1s
for {set i 0} {$i < 4} {incr i} {
    puts "LC$i=[lindex [mrd -force 0x44A00048 1] 1]"
    after 1000
}
# (b) rom_blob 抽点：v2 头/中/尾 + v3 头/尾
puts "V2H=[lrange [mrd -force 0x8A000000 4] 1 end]"
puts "V2M=[lrange [mrd -force 0x8A080000 4] 1 end]"
puts "V3H=[lrange [mrd -force 0x8A040000 4] 1 end]"
puts "V3T=[lrange [mrd -force 0x8A047F00 4] 1 end]"
after 3000
puts "V2H2=[lrange [mrd -force 0x8A000000 4] 1 end]"
puts "V2M2=[lrange [mrd -force 0x8A080000 4] 1 end]"
puts "V3H2=[lrange [mrd -force 0x8A040000 4] 1 end]"
puts "V3T2=[lrange [mrd -force 0x8A047F00 4] 1 end]"
exit
