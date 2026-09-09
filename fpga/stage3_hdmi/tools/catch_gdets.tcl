# catch_gdets.tcl — 等当前 postprocess 完成后取 g_dets（注入帧的修复版解码结果）
set OUT [file normalize [file join [file dirname [info script]] ".." "dumps"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc scratch {a} { set s [mrd -force $a 1]; scan [lindex $s 1] %x v; return $v }
set n0 [scratch 0x8C300000]
set t0 [clock seconds]
puts "CG: 等 postprocess 完成（infer>N0=$n0 或 stage 回 jobs）..."
while {1} {
    after 2000
    set ni [scratch 0x8C300000]; set st [scratch 0x8C300010]
    if {$ni > $n0} break
    if {$st < 139} break
    if {[clock seconds] - $t0 > 240} { puts "CG: 超时 ni=$ni st=$st"; exit 1 }
}
puts "CG: infer=$ni stage=$st，dump g_dets..."
mrd -bin -file [file join $OUT "inj_fix_gdets.bin"] 0x88000000 1801
puts "CG: 完成"
exit
