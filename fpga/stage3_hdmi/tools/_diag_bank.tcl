proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
# 相机速率（行计数翻转）
set frames 0; set inpause 1
set t0 [clock milliseconds]
set gf0 [rd32 0x8C300004]
while {[expr {[clock milliseconds] - $t0}] < 8000} {
    set d [rd32 0x44A00048]
    set lc [expr {($d >> 17) & 0x1FF}]
    if {$lc != 479} { if {$inpause} { incr frames } ; set inpause 0 } else { set inpause 1 }
    after 40
}
set gf1 [rd32 0x8C300004]
set dt [expr {([clock milliseconds] - $t0)/1000.0}]
puts [format "BANK: 相机帧=%d (%.2f fps)  fw g_frame_cnt 增量=%d" $frames [expr {$frames/$dt}] [expr {($gf1 - $gf0) & 0xFFFFFFFF}]]
# 三 bank 尾字 ×3 轮（间隔 1.5s，看每帧是否变化=主判据活性）
for {set r 0} {$r < 3} {incr r} {
    set t0v [rd32 0x8C09C97C]; set t1v [rd32 0x8C19C97C]; set t2v [rd32 0x8C29C97C]
    puts [format "BANK: tail 轮%d b0=%08X b1=%08X b2=%08X" $r $t0v $t1v $t2v]
    after 1500
}
puts "BANK_DONE"
exit
