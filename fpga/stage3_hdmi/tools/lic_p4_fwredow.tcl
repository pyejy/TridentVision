# ============================================================================
# lic_p4_fwredow.tcl — P4 wrfix：固件重 dow 恢复 + 推理验证（对齐 lic_reh_b2 段3-5）
# 前置：license 已解锁（STATUS=0x47 已实证）；只 JTAG，不动 flash。
# ============================================================================
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set FW_ELF [file join $ROOT "fw" "build" "tv3h_fw.elf"]

proc rd32 {addr} {
    set r [mrd $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}

puts "REDOW_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"
puts "REDOW_FW=$FW_ELF exists=[file exists $FW_ELF]"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}

set st [rd32 0x44A00200]
puts [format "REDOW_STATUS_PRE=0x%08X" $st]

catch {stop}
rst -processor
after 300
dow $FW_ELF
puts "REDOW_DOW=done"
con
puts "REDOW_CON=done（等 60s：相机上电 ~35s + 首轮识别）"
after 60000

set st [rd32 0x44A00200]
set s1 [rd32 0x8C300000]
after 8000
set s2 [rd32 0x8C300000]
puts [format "REDOW_STATUS=0x%08X" $st]
puts [format "REDOW_SCRATCH1=0x%08X REDOW_SCRATCH2=0x%08X" $s1 $s2]
puts "REDOW_INFER_RUNNING=[expr {$s2 > $s1 ? {ok} : {fail}}]"
set tr [rd32 0x44A00220]
puts [format "REDOW_TRIAL_REMAIN=0x%08X" $tr]

puts "REDOW_DONE"
exit
