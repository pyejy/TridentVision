# live_dump_decisive.tcl — 实况决定性取证（只读，不停核不烧板）
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat live_dump_decisive.tcl'
set OUT  [file normalize [file join [file dirname [info script]] ".." "dumps"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}

puts "LVDMP: SCRATCH 前 = [mrd -force 0x8C300000 6]"

# 1) 头输出激活区（覆盖 6 个 BOX/CLS 点：0x117898*32=0x22F1200 .. 0x2366420）
puts "LVDMP: dump live_heads..."
mrd -bin -file [file join $OUT "live_heads2.bin"] 0x822F1200 120000

# 2) 输入区（当前周期 crop 内容）
puts "LVDMP: dump live_input2..."
mrd -bin -file [file join $OUT "live_input2.bin"] 0x80000000 73728

# 3) g_ndet + g_dets（fw 解码结果）
puts "LVDMP: dump gdets..."
mrd -bin -file [file join $OUT "live_gdets.bin"] 0x88000000 1801

# 4) g_zall（sigmoid 后 z 值，fw 解码中间量）
puts "LVDMP: dump gzall..."
mrd -bin -file [file join $OUT "live_gzall.bin"] 0x88020F40 15120

# 5) g_boxes
puts "LVDMP: dump gboxes..."
mrd -bin -file [file join $OUT "live_gboxes.bin"] 0x88020368 756

# 6) 权重抽查：8 段 × 2048 字，覆盖 31MB
puts "LVDMP: weights 抽查..."
foreach i {0 1 2 3 4 5 6 7} {
    set off [expr {$i * 0x400000}]
    mrd -bin -file [file join $OUT "wsamp_$i.bin"] [expr {0x80080000 + $off}] 2048
}

# 7) rom 抽查：头部 4096 字
puts "LVDMP: rom 抽查..."
mrd -bin -file [file join $OUT "romsamp.bin"] 0x8A000000 4096

puts "LVDMP: SCRATCH 后 = [mrd -force 0x8C300000 6]"
puts "LVDMP: 完成"
exit
