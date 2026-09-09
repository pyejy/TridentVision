# _diag_now.tcl — 紧急诊断：license 门控 / 相机卡死 / 固件异常 三嫌疑一把读
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
puts "DIAG_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}

# 嫌疑1：license / 试用帧
set st [rd32 0x44A00200]
set tr [rd32 0x44A00220]
puts [format "DIAG_LIC_STATUS=0x%08X (bit1 unlocked=%d bit2 full=%d)" $st [expr {($st>>1)&1}] [expr {($st>>2)&1}]]
puts [format "DIAG_TRIAL_REMAIN=0x%08X (%d)" $tr $tr]

# 嫌疑2：相机 GVCP/行计数（双读 3s 间隔看动不动）
set d0 [rd32 0x44A00048]
after 3000
set d1 [rd32 0x44A00048]
puts [format "DIAG_DBG48 raw %08X -> %08X ; line %d -> %d ; gvcp %d -> %d" \
    $d0 $d1 [expr {($d0>>17)&0x1FF}] [expr {($d1>>17)&0x1FF}] [expr {($d0>>5)&0x1F}] [expr {($d1>>5)&0x1F}]]
puts "DIAG_LINE_MOVING=[expr {$d0 != $d1 ? {yes} : {no}}]"

# 嫌疑3：推理在跑？SCRATCH[0] 三读（4s 间隔）；ndet/shown 快照
set s0 [rd32 0x8C300000]
set nd [rd32 0x8C300008]
set sh [rd32 0x8C30000C]
after 4000
set s1 [rd32 0x8C300000]
after 4000
set s2 [rd32 0x8C300000]
puts [format "DIAG_SCRATCH0 %d -> %d -> %d" $s0 $s1 $s2]
puts "DIAG_INFER_RUNNING=[expr {$s2 > $s0 ? {yes} : {no}}]"
puts [format "DIAG_NDET=%d SHOWN=%d" $nd $sh]
puts [format "DIAG_STAGE(SCRATCH4)=%d FINISHok(259?)=%d" [rd32 0x8C300010] 259]
puts "DIAG_DONE"
exit
