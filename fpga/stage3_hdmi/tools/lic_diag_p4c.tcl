# ============================================================================
# lic_diag_p4c.tcl — P4 wrfix 诊断3：相机重启后 SCRATCH 递增验证（只读）
# ============================================================================
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}

puts "DIAG3_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}

set st [rd32 0x44A00200]
puts [format "DIAG3_STATUS=0x%08X" $st]

# SCRATCH 三轮双读（各 8s 间隔），抓低频帧
set s0 [rd32 0x8C300000]
after 8000
set s1 [rd32 0x8C300000]
after 8000
set s2 [rd32 0x8C300000]
after 8000
set s3 [rd32 0x8C300000]
puts [format "DIAG3_SCRATCH 0x%08X -> 0x%08X -> 0x%08X -> 0x%08X" $s0 $s1 $s2 $s3]
puts "DIAG3_SCRATCH_MOVING=[expr {$s3 > $s0 ? {yes} : {no}}]"

# 流状态复采
set d [rd32 0x44A00048]
puts [format "DIAG3_GVCP raw=0x%08X gvcp=%d line=%d" $d [expr {($d >> 5) & 0x1F}] [expr {($d >> 17) & 0x1FF}]]

puts "DIAG3_DONE"
exit
