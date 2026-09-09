# lic_diag_wr.tcl — 写通道 stalled 定位：读探针 / RO 写探针 / stop 后写探针
proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
puts "DIAG_START [clock format [clock seconds] -format {%H:%M:%S}]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
puts "DIAG_STATE=[state]"

# 探针1：读 STATUS（上次写 stalled 后读是否还活着）
if {[catch {set v [rd32 0x44A00200]; puts [format "DIAG_RD_STATUS=0x%08X" $v]} e]} {
    puts "DIAG_RD_STATUS=STALL: $e"
}

# 探针2：写 STATUS（RO，default 分支无操作但 wr_fire 应正常完成）
if {[catch {mwr 0x44A00200 0xDEADBEEF; puts "DIAG_WR_RO=done"} e]} {
    puts "DIAG_WR_RO=STALL: $e"
}

# 探针3：再读 STATUS（应仍 0x41 族，验证 RO 无副作用 + 总线未死锁）
if {[catch {set v [rd32 0x44A00200]; puts [format "DIAG_RD2_STATUS=0x%08X" $v]} e]} {
    puts "DIAG_RD2_STATUS=STALL: $e"
}

# 探针4：stop MB 后写 KEY0（排除 Running 态 MDM 竞争）
catch {stop}
after 300
puts "DIAG_STATE2=[state]"
if {[catch {mwr 0x44A00210 0xF0E1D2C3; puts "DIAG_WR_KEY0_STOPPED=done"} e]} {
    puts "DIAG_WR_KEY0_STOPPED=STALL: $e"
}
catch {con}
puts "DIAG_DONE"
exit
