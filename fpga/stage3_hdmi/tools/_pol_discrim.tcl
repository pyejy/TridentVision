connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "POLDISC: 当前 pin=0（reg=3）状态"
puts "POLDISC: 0x44=[mrd -force 0x44A00044 1] DBG48=[mrd -force 0x44A00048 1]"
puts "POLDISC: === 写 2 → pin=1（若高有效=相机上电）观察 30s ==="
mwr -force 0x44A00044 2
for {set i 0} {$i < 6} {incr i} {
    after 5000
    puts "POLDISC: +[expr ($i+1)*5]s pin=1 DBG48=[mrd -force 0x44A00048 1] S1=[mrd -force 0x8C300004 1]"
}
puts "POLDISC: === 写 3 → pin=0 对照 10s ==="
mwr -force 0x44A00044 3
for {set i 0} {$i < 2} {incr i} {
    after 5000
    puts "POLDISC: +[expr ($i+1)*5]s pin=0 DBG48=[mrd -force 0x44A00048 1] S1=[mrd -force 0x8C300004 1]"
}
exit
