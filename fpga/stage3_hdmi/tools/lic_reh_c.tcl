# ============================================================================
# lic_reh_c.tcl — 干净重烧 + 错误 key 桩（干净 MDM 链下判定 MB AXIL 写是否工作）
# 背景：段B 的 MDM mwr stalled 后 MDM 调试链进入 instruction insert overrun 故障态，
#       后续一切 mrd/mwr/stp 观测均不可信。重烧 bit 获得完全干净的初始状态。
# ============================================================================
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set STUB_BAD [file join $ROOT "tools" "_licstub_bad.elf"]

proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}

puts "LIC_C_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "LIC_C_BURN=done"
after 20000

targets -set -filter {name =~ "*MicroBlaze #0*"}
set st [rd32 0x44A00200]
puts [format "LIC_C_STATUS=0x%08X (期望 0x41 族锁定态)" $st]
if {($st & 0x41) != 0x41 || ($st & 0x02) != 0} {
    puts "LIC_C_ABORT: 锁定态不符，停下"
    exit 2
}

# ---- 错误 key 桩：stop → rst（清 icache + PC=0）→ dow → stp 追踪前 6 条 ----
catch {stop}
after 300
mwr -force 0x00007800 0x0
mwr -force 0x00007804 0x0
rst -processor
after 300
dow $STUB_BAD
puts "LIC_C_PC0=[lindex [rrd pc] end]"
puts "LIC_C_LMB0=[lindex [mrd -force 0x00000000 2] 0]"
for {set i 1} {$i <= 6} {incr i} {
    catch {stp} e
    if {$e ne ""} { puts "LIC_C_STP$i=ERR: $e"; break }
    puts "LIC_C_STP$i pc=[lindex [rrd pc] end] r4=[lindex [rrd r4] end] r5=[lindex [rrd r5] end] r6=[lindex [rrd r6] end]"
}
puts "LIC_C_MARK0=[lindex [mrd -force 0x00007800 2] 0]"

# ---- 继续跑完（KEY 写在此段） ----
con
after 2000
catch {stop}
after 200
puts "LIC_C_PC_END=[lindex [rrd pc] end]"
puts "LIC_C_MARKS=[mrd -force 0x00007800 2]"
set st [rd32 0x44A00200]
puts [format "LIC_C_STATUS_WRONGKEY=0x%08X" $st]
puts "LIC_WRONGKEY_REJECT=[expr {($st & 0x02) == 0 ? {ok} : {fail}}]"
puts "LIC_C_DONE"
exit
