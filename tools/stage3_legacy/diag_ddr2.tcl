# diag_ddr2.tcl — 挂死范围分级定位（2026-07-23）
# U1: 未映射地址 0x70000000 → 期望 DECERR 报错返回（xbar 活）
# U2: LMB 0x100 → 确认核未被 U1 拖死
# U3: DDR 基址 0x80000000 → 若挂死 = M00/MIG 段实锤（放最后）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "DDRD2: 烧录完成，等 3s"
after 3000
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "DDRD2: state=[state]"
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

if {[catch {mrd -force 0x70000000} e]} { puts "DDRD2: U1 unmapped ERR: $e" } \
else { puts "DDRD2: U1 unmapped = [_hexof $e]（意外成功）" }
after 300
if {[catch {mrd -force 0x100} e]} { puts "DDRD2: U2 LMB ERR: $e（核已被 U1 拖死！）" } \
else { puts "DDRD2: U2 LMB 0x100 = [_hexof $e]（核活）" }
after 300
if {[catch {mrd -force 0x80000000} e]} { puts "DDRD2: U3 DDR ERR: $e" } \
else { puts "DDRD2: U3 DDR 0x80000000 = [_hexof $e]（意外成功）" }
after 300
if {[catch {mrd -force 0x100} e]} { puts "DDRD2: U4 LMB ERR: $e（U3 后核死）" } \
else { puts "DDRD2: U4 LMB 0x100 = [_hexof $e]（U3 后核仍活！）" }
puts "DDRD2: done"
exit
