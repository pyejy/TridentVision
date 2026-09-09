# feed_val_person.tcl — 产线灌 person 验证图：冻结裁剪 → 灌输入 → 等 2 帧 → 抓 g_dets
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set INP  [file normalize [file join $ROOT ".." "cam_test" "multi_input.bin"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
# bisect bit2：禁裁剪（pool_feed 输入区不被相机覆写）
mwr -force 0x8C30001C 0x4
puts "FEED: SCRATCH[7]=4（裁剪冻结），读回 [lindex [mrd -force 0x8C30001C 1] 1]"
mwr -force -bin -file $INP 0x80000000 73728
puts "FEED: person 输入已灌 @0x80000000（73728 字）首字 [lindex [mrd -force 0x80000000 1] 1]"
con
after 1500
catch {stop}
after 200
puts "FEED: SCRATCH[0..3] = [mrd -force 0x8C300000 4]"
mrd -force -bin -file [file join $ROOT "dumps" "rearch_gdets_person.bin"] 0x88000000 7204
puts "FEED: g_dets 已抓 -> dumps/rearch_gdets_person.bin"
# 恢复实时裁剪
mwr -force 0x8C30001C 0x0
puts "FEED: SCRATCH[7]=0（恢复实时）"
con
exit
