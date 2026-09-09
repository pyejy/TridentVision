connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "COLDBOOT: pin=1 断电 30s（低有效假设下彻底冷断）"
mwr -force 0x44A00044 2
after 30000
puts "COLDBOOT: pin=0 上电，观察 70s 冷启动"
mwr -force 0x44A00044 3
for {set i 0} {$i < 7} {incr i} {
    after 10000
    puts "COLDBOOT: +[expr ($i+1)*10]s DBG48=[mrd -force 0x44A00048 1] S1=[mrd -force 0x8C300004 1] WD=[mrd -force 0x44A0008C 1]"
}
exit
