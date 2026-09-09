# diag_ddr.tcl — T5 DDR 读 overrun 专项诊断（2026-07-23）
# 背景：verify_fix T1/T3/T4 已过（uartlite/CFG 复活），但首次 mrd 0x80600008
# 报 "MicroBlaze data read overrun"。本脚本重烧 bit、加长 MIG 等待，分级测：
#   D1: 0x80600000 读 ×5（首次慢 or 持续挂）
#   D2: 0x80600000 写读回环
#   D3: 0x88000000（fw 区）读
#   D4: LMB 0x100 读（MDM 健康对照）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
puts "DDRD: bit=[file exists $BIT]"
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "DDRD: 烧录完成，等 MIG 校准 5s..."
after 5000
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "DDRD: state=[state]"
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

for {set i 0} {$i < 5} {incr i} {
    if {[catch {mrd -force 0x80600000} e]} { puts "DDRD: D1 try$i ERR: $e" } \
    else { puts "DDRD: D1 try$i = [_hexof $e]" }
    after 500
}
if {[catch {mwr -force 0x80600000 0x12345678} e]} { puts "DDRD: D2 write ERR: $e" } \
else { puts "DDRD: D2 write ok" }
after 200
if {[catch {mrd -force 0x80600000} e]} { puts "DDRD: D2 readback ERR: $e" } \
else { puts "DDRD: D2 readback = [_hexof $e] (want 12345678)" }
if {[catch {mrd -force 0x88000000} e]} { puts "DDRD: D3 ERR: $e" } \
else { puts "DDRD: D3 0x88000000 = [_hexof $e]" }
puts "DDRD: D4 LMB 0x100 = [_hexof [mrd -force 0x100]]"
puts "DDRD: done"
exit
