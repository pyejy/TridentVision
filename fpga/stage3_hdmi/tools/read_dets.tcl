connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
# g_dets @0x88000000，Det = {f32 x1,y1,x2,y2,score; i32 cls} = 24B = 6 words
puts "DETS: [mrd -force 0x88000000 24]"
# 头几个 det 之后的槽位（score 应为 0 或维持旧值）
puts "DETS_TAIL: [mrd -force [expr {0x88000000 + 40*24}] 12]"
exit
