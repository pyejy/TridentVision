# ============================================================================
# lic_diag_p4.tcl — P4 wrfix 段B 后诊断：解锁保持？固件在跑？SCRATCH 是否递增？
# 只读诊断，不写任何寄存器、不复位。
# ============================================================================
proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}

puts "DIAG_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
puts "DIAG_TARGET=[targets]"

# 1) license 状态应仍为 0x47 族（PL 未复位，unlock_full 保持）
set st [rd32 0x44A00200]
puts [format "DIAG_STATUS=0x%08X" $st]

# 2) MB 是否在跑
catch {state} stmsg
puts "DIAG_STATE=$stmsg"

# 3) SCRATCH 双读 10s 间隔
set s1 [rd32 0x8C300000]
after 10000
set s2 [rd32 0x8C300000]
puts [format "DIAG_SCRATCH1=0x%08X DIAG_SCRATCH2=0x%08X" $s1 $s2]
puts "DIAG_SCRATCH_MOVING=[expr {$s2 > $s1 ? {yes} : {no}}]"

# 4) 引擎/GigE 活动抽查：axil_cfg 状态字（0x44A00000 域）与 romdma 状态
set e0 [rd32 0x44A00000]
set e4 [rd32 0x44A00004]
set r0 [rd32 0x44A00100]
puts [format "DIAG_AXIL_00=0x%08X DIAG_AXIL_04=0x%08X DIAG_ROMDMA_00=0x%08X" $e0 $e4 $r0]

puts "DIAG_DONE"
exit
