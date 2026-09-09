# ============================================================================
# lic_reh_b.tcl — P4 license 链演练 段B：错误 key 反例 → 正确解锁 → 固件重启 → 推理验证
# 前置：段A 已完成（lic_fp.txt / lic_key.txt 存在，FPGA 处锁定态）
# 用法：_lic_reh_b.bat（xsct 前台，日志 >> cap_debug/lic_rehearsal.log）
# 纪律：任何一步不符合预期立即停下（exit 非零），不硬推；只经 JTAG，不动 flash。
# ============================================================================
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set CAPD [file join $ROOT "cap_debug"]

proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
proc wr32 {addr val} {
    mwr $addr [format 0x%08X $val]
    puts [format "LIC_WR 0x%08X <- 0x%08X" $addr $val]
}

puts "LIC_B_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"

# ---- 读取 keygen 产物 ----
set fh [open [file join $CAPD "lic_key.txt"] r]
set kd [read $fh]
close $fh
if {![regexp {FULL=([0-9A-F]{24})} $kd -> full_hex]} {
    puts "LIC_B_FATAL: lic_key.txt 无 FULL= 行: $kd"
    exit 2
}
set k0 [expr 0x[string range $full_hex 0 7]]
set k1 [expr 0x[string range $full_hex 8 15]]
set k2 [expr 0x[string range $full_hex 16 23]]
puts "LIC_FULL_KEY=$full_hex"
puts [format "LIC_KEY_SPLIT K0=0x%08X K1=0x%08X K2=0x%08X" $k0 $k1 $k2]

connect
targets -set -filter {name =~ "*MicroBlaze #0*"}

# ---- 1) 错误 key 反例：KEY0/KEY1 正确，KEY2 = K2 ^ 0xDEADBEEF，期望仍锁定 ----
set k2bad [expr {$k2 ^ 0xDEADBEEF}]
wr32 0x44A00210 $k0
wr32 0x44A00214 $k1
wr32 0x44A00218 $k2bad
after 500
set st [rd32 0x44A00200]
puts [format "LIC_STATUS_WRONGKEY=0x%08X" $st]
if {($st & 0x02) != 0} {
    puts "LIC_WRONGKEY_REJECT=fail"
    puts "LIC_B_ABORT: 错误 key 竟然解锁，停下不硬推"
    exit 3
}
puts "LIC_WRONGKEY_REJECT=ok"

# ---- 2) 正确 key 解锁：KEY0→KEY1→KEY2（写 KEY2 触发比对） ----
wr32 0x44A00210 $k0
wr32 0x44A00214 $k1
wr32 0x44A00218 $k2
after 500
set st [rd32 0x44A00200]
puts [format "LIC_STATUS_UNLOCKED=0x%08X" $st]
# 期望 bit1 unlocked=1 且 bit2 unlock_full=1（0x47 族）
if {($st & 0x06) != 0x06} {
    puts "LIC_UNLOCK=fail"
    puts "LIC_B_ABORT: 正确 key 未解锁，停下不硬推"
    exit 4
}
puts "LIC_UNLOCK=ok"

# ---- 3) 固件重启：锁定期间固件卡 job 轮询，必须复位处理器才能进正常循环 ----
rst -processor
con
puts "LIC_FW_RESTART=done（等 60s：相机上电 ~35s + 首轮识别）"
after 60000

# ---- 4) 推理活动验证：SCRATCH[0] 每帧自增，双读 8s 间隔期望递增 ----
set s1 [rd32 0x8C300000]
after 8000
set s2 [rd32 0x8C300000]
puts [format "LIC_SCRATCH_RUN1=0x%08X LIC_SCRATCH_RUN2=0x%08X" $s1 $s2]
puts "LIC_INFER_RUNNING=[expr {$s2 > $s1 ? {ok} : {fail}}]"

# ---- 5) 持久化寄存器抽查：TRIAL_REMAIN 应 0（未加载试用） ----
set tr [rd32 0x44A00220]
puts [format "LIC_TRIAL_REMAIN=0x%08X" $tr]
puts "LIC_TRIAL_ZERO=[expr {$tr == 0 ? {ok} : {fail}}]"

puts "LIC_B_DONE"
exit
