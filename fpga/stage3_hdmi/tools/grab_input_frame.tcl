# grab_input_frame.tcl — 抓当前实况 96×96 网络输入帧（回归集扩充用）
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat grab_input_frame.tcl live_input3.bin'
# 原理：等 jobs 中段（crop 已写完、输入区稳定）→ 停核（仅数秒）→ dump 输入区 → 立即 con 恢复自由跑。
set OUT  [file normalize [file join [file dirname [info script]] ".." "dumps"]]
set NAME [lindex $argv 0]
if {$NAME eq ""} { set NAME "live_input3.bin" }
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc scratch4 {} { set s [mrd -force 0x8C300010 1]; scan [lindex $s 1] %x v; return $v }
proc infer {}    { set s [mrd -force 0x8C300000 1]; scan [lindex $s 1] %x v; return $v }

# 等 jobs 中段（st 10..130，避开 crop/postprocess 窗口）
puts "GRAB: 等 jobs 中段..."
set t0 [clock seconds]
while {1} {
    set st [scratch4]
    if {$st >= 10 && $st <= 130} break
    after 300
    if {[clock seconds] - $t0 > 120} { puts "GRAB: 超时 st=$st"; exit 1 }
}
set NI [infer]
stop
after 200
puts "GRAB: 停核 @stage=[scratch4] infer=$NI，dump 输入区..."
mrd -bin -file [file join $OUT $NAME] 0x80000000 73728
puts "GRAB: 回验头2字 = [mrd -force 0x80000000 2]"
con
after 300
puts "GRAB: 已 con 恢复自由跑（stage=[scratch4]），帧存 $NAME"
exit
