# ============================================================================
# lic_reh_b2.tcl — P4 license 演练 段B2：MB stub 通道（绕过 MDM W-first 触发的
#                  demux 流浪 W 缺陷——AXI 外设空间 MDM 写 stalled 已实证）
# 流程：错误 key 桩 → STATUS 验证拒绝 → 正确 key 桩 → STATUS 验证解锁 →
#       恢复固件 tv3h_fw.elf → 60s → SCRATCH 递增验证 → TRIAL_REMAIN 抽查
# 纪律：任何一步不符预期立即 exit 非零，不硬推；只 JTAG，不动 flash。
# ============================================================================
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set CAPD [file join $ROOT "cap_debug"]
set STUB_BAD [file join $ROOT "tools" "_licstub_bad.elf"]
set STUB_OK  [file join $ROOT "tools" "_licstub_ok.elf"]
set FW_ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]

proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
# 跑桩并等完成标记（0x7804 == DEAD00<want>），超时返回 0
# 注：照 stub4k/stub5 先例——不 rst -processor（rst 会扰乱 dow 设置的 PC，实测跑飞）
proc run_stub {elf want} {
    catch {stop}
    after 300
    mwr -force 0x00007800 0x0
    mwr -force 0x00007804 0x0
    dow $elf
    puts "LIC_B2: PC0=[rrd pc]"
    con
    for {set i 1} {$i <= 15} {incr i} {
        after 300
        set m [lindex [mrd -force 0x00007804] end]
        if {[string match -nocase "*DEAD00$want*" $m]} { return 1 }
    }
    return 0
}

puts "LIC_B2_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}

# ---- 1) 错误 key 反例 ----
puts "LIC_B2: 跑错误 key 桩（KEY2^0xDEADBEEF）..."
if {![run_stub $STUB_BAD 11]} {
    puts "LIC_WRONGKEY_STUB=timeout（桩未跑完——MB AXIL 写亦挂？如实停下）"
    exit 3
}
catch {stop}
set st [rd32 0x44A00200]
puts [format "LIC_STATUS_WRONGKEY=0x%08X" $st]
if {($st & 0x02) != 0} {
    puts "LIC_WRONGKEY_REJECT=fail（错误 key 竟然解锁，停下）"
    exit 4
}
puts "LIC_WRONGKEY_REJECT=ok"

# ---- 2) 正确 key 解锁 ----
puts "LIC_B2: 跑正确 key 桩..."
if {![run_stub $STUB_OK 21]} {
    puts "LIC_OKKEY_STUB=timeout（桩未跑完，停下）"
    exit 5
}
catch {stop}
set st [rd32 0x44A00200]
puts [format "LIC_STATUS_UNLOCKED=0x%08X" $st]
if {($st & 0x06) != 0x06} {
    puts "LIC_UNLOCK=fail（正确 key 未解锁，停下）"
    exit 6
}
puts "LIC_UNLOCK=ok"

# ---- 3) 恢复固件（桩已冲掉 LMB，重 dow REARCH 固件）→ 干净起跑 ----
puts "LIC_B2: 恢复固件 $FW_ELF ..."
rst -processor
after 300
dow $FW_ELF
puts "LIC_FW_REDOW=done"
con
puts "LIC_B2: 等 60s（相机上电 ~35s + 首轮识别）..."
after 60000

# ---- 4) 推理活动验证 ----
set s1 [rd32 0x8C300000]
after 8000
set s2 [rd32 0x8C300000]
puts [format "LIC_SCRATCH_RUN1=0x%08X LIC_SCRATCH_RUN2=0x%08X" $s1 $s2]
puts "LIC_INFER_RUNNING=[expr {$s2 > $s1 ? {ok} : {fail}}]"

# ---- 5) TRIAL_REMAIN 抽查（期望 0，未加载试用） ----
set tr [rd32 0x44A00220]
puts [format "LIC_TRIAL_REMAIN=0x%08X" $tr]
puts "LIC_TRIAL_ZERO=[expr {$tr == 0 ? {ok} : {fail}}]"

puts "LIC_B2_DONE"
exit
