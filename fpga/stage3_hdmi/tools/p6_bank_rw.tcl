# p6_bank_rw.tcl — DDR 一致性实验：魔术字写读回 + stamp 活动计数
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "P6R: SCRATCH[0..3] = [mrd -force 0x8C300000 4]"
puts "P6R: 写魔术字 0xCAFEBABE @bank0+0"
mwr -force 0x8C000000 0xCAFEBABE
after 50
puts "P6R: 立即读回 = [mrd -force 0x8C000000 1]"
after 300
puts "P6R: 300ms 后读回（相机覆写会清掉） = [mrd -force 0x8C000000 1]"
# stamp 区域深扫：bank1 的 y=2..21 顶带（stamp_fps 数字区 x<80）找 0x001F
set found 0
for {set y 2} {$y <= 21} {incr y} {
    set addr [format 0x%X [expr 0x8C100000 + $y*1280]]
    set v [mrd -force $addr 8]
    puts "P6R: bank1 y=$y x0..15 = $v"
}
puts "P6R: DONE"
exit
