# ============================================================================
# lic_reh_a.tcl — P4 license 链演练 段A：JTAG 烧录 + 锁定态取证
# 用法：_lic_reh_a.bat（xsct 前台，日志 >> cap_debug/lic_rehearsal.log）
# 纪律：只 JTAG 烧录，绝不动 QSPI flash；锁定态取证不 rst -processor。
# ============================================================================
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set CAPD [file join $ROOT "cap_debug"]

proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}

puts "LIC_A_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
puts "LIC_A_BIT=$BIT exists=[file exists $BIT]"

# ---- 1) 烧录 ----
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "LIC_BURN=done"
after 20000
# TF loader 自动重载权重（~10-15s）+ 固件 boot 起步

# ---- 2) 锁定态取证（经 MDM 直接读，不复位处理器） ----
targets -set -filter {name =~ "*MicroBlaze #0*"}
puts "LIC_A_TARGET=[targets]"

set st [rd32 0x44A00200]
puts "LIC_STATUS_LOCKED=[format 0x%08X $st]"
# 期望 bit0 dna_valid=1、bit1 unlocked=0、bit6 keys_ready=1（0x41 族）
set ok_status [expr {($st & 0x01) != 0 && ($st & 0x02) == 0 && ($st & 0x40) != 0}]
puts "LIC_LOCKED_STATUS=[expr {$ok_status ? {ok} : {fail}}]"

set fp0 [rd32 0x44A00204]
set fp1 [rd32 0x44A00208]
set fp2 [rd32 0x44A0020C]
puts [format "LIC_FP0=0x%08X LIC_FP1=0x%08X LIC_FP2=0x%08X" $fp0 $fp1 $fp2]
set fp_hex [format "%08X%08X%08X" $fp0 $fp1 $fp2]
puts "LIC_FP=$fp_hex"
# 指纹单独落盘，供 prf_ref.py keygen 使用
set fh [open [file join $CAPD "lic_fp.txt"] w]
puts $fh $fp_hex
close $fh

# 推理活动标志：引擎锁定期间固件卡 job 轮询，SCRATCH[0] 应不动
set s1 [rd32 0x8C300000]
after 8000
set s2 [rd32 0x8C300000]
puts [format "LIC_SCRATCH_LOCKED1=0x%08X LIC_SCRATCH_LOCKED2=0x%08X" $s1 $s2]
puts "LIC_LOCKED_STATIC=[expr {$s1 == $s2 ? {ok} : {fail}}]"

puts "LIC_A_DONE"
exit
