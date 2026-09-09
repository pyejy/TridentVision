# inject_catch.tcl — 注入固定输入并捕获同帧全激活（决定性配对实验）
# 原理：postprocess 期间 crop 已静止、引擎空闲 → 停核覆写输入区 → con 后下一周期
#       job0 消费注入帧 → 再捕获该周期 postprocess 起点（act=注入帧的精确激活）。
set OUT  [file normalize [file join [file dirname [info script]] ".." "dumps"]]
set INJ  [file join $OUT "live_input2.bin"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}

proc scratch4 {} { set s [mrd -force 0x8C300010 1]; scan [lindex $s 1] %x v; return $v }
proc infer {}    { set s [mrd -force 0x8C300000 1]; scan [lindex $s 1] %x v; return $v }

# 1) 等到 postprocess（SCRATCH[4]>=250）
puts "INJ: 等待 postprocess..."
set t0 [clock seconds]
while {[scratch4] < 250} {
    after 1000
    if {[clock seconds] - $t0 > 240} { puts "INJ: 等 postprocess 超时"; exit 1 }
}
stop
after 200
set N0 [infer]
puts "INJ: 已停核 @postprocess, infer=N0=$N0, stage=[scratch4]"

# 2) 注入固定输入
puts "INJ: 覆写输入区（live_input2.bin, 73728 字）..."
mwr -force -bin -file $INJ 0x80000000 73728
puts "INJ: 回验头2字 = [mrd -force 0x80000000 2]"

# 3) con，等下一周期 postprocess（严格 infer==N0+1 且 stage>=250）
#    P3b：snapshot 窗口缩至 ~25ms，2000ms 粗轮询必漏帧——加密至 40ms，漏帧即报错重跑
con
puts "INJ: 已 con，等注入帧周期..."
set t1 [clock seconds]
while {1} {
    after 40
    set ni [infer]; set st [scratch4]
    if {$ni == $N0 + 1 && $st >= 250} break
    if {$ni > $N0 + 1} { puts "INJ: 注入帧窗口漏过（infer=$ni>N0+1），请重跑"; exit 1 }
    if {[clock seconds] - $t1 > 240} { puts "INJ: 等注入周期超时 ni=$ni st=$st"; exit 1 }
}
stop
after 200
puts "INJ: 捕获 @infer=[infer] stage=[scratch4]"

# 4) dump 注入帧的全激活 + 头区
puts "INJ: dump inj_act（3.5MB）..."
mrd -bin -file [file join $OUT "inj_act.bin"] 0x82000000 886000
puts "INJ: dump inj_gzall..."
mrd -bin -file [file join $OUT "inj_gzall.bin"] 0x88020F40 15120
puts "INJ: 完成（g_dets 待 postprocess 结束后另取）"
exit
