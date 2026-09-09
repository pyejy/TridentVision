# ============================================================================
# lic_diag_p4b.tcl — P4 wrfix 诊断2：相机/GigE 流状态采样（只读）
# 0x44A00048: GVCP 状态字（bit[9:5]=gvcp cnt, bit[25:17]=line cnt；479=静止）
# ============================================================================
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}

puts "DIAG2_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}

# 连采 6 次 × 2s，看 gvcp/line 是否动
for {set i 0} {$i < 6} {incr i} {
    set d [rd32 0x44A00048]
    set g [expr {($d >> 5) & 0x1F}]
    set lc [expr {($d >> 17) & 0x1FF}]
    puts [format "DIAG2_SAMPLE%d raw=0x%08X gvcp=%d line=%d %s" $i $d $g $lc [expr {$lc != 479 ? "MOVING" : "static"}]]
    after 2000
}

# watchdog / relay 寄存器现状（只读）
set wd [rd32 0x44A0008C]
set rl [rd32 0x44A00044]
puts [format "DIAG2_WD_TIMEOUT=0x%08X DIAG2_RELAY=0x%08X" $wd $rl]

# 同步再确认 license 与 SCRATCH
set st [rd32 0x44A00200]
set s1 [rd32 0x8C300000]
puts [format "DIAG2_STATUS=0x%08X DIAG2_SCRATCH=0x%08X" $st $s1]

puts "DIAG2_DONE"
exit
