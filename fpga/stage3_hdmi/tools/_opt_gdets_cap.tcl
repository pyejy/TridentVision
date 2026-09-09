# _opt_gdets_cap.tcl — 握手式 g_dets 捕获（SCRATCH[62]=0x6D17 → fw 自旋 → dump → 释放）
# 用法：run_xsct.py _opt_gdets_cap.tcl <out.txt>   （产物 dumps/_opt_gdets.bin，改 OUTBIN 换名）
set ROOT   [file normalize [file join [file dirname [info script]] ".."]]
set OUTBIN [file join $ROOT "dumps" "_opt_gdets.bin"]
if {[info exists argc] && $argc >= 1} { set OUTBIN [lindex $argv 0] }
connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB"; disconnect; exit 1 }
proc scratch {a} { set s [mrd -force $a 1]; scan [lindex $s 1] %x v; return $v }
puts "CAP: infer=[scratch 0x8C300000] stage=[scratch 0x8C300010]，发起捕获握手..."
mwr -force 0x8C3000F8 0x6D17
set t0 [clock seconds]
set ack 0
while {1} {
    after 100
    if {[scratch 0x8C3000FC] == 0x6D17} { set ack 1; break }
    if {[clock seconds] - $t0 > 15} break
}
if {!$ack} { puts "CAP: 握手超时（fw 未到帧尾？）"; mwr -force 0x8C3000F8 0; disconnect; exit 1 }
puts "CAP: ack 到手，infer=[scratch 0x8C300000] ndet=[scratch 0x8C300008]，dump..."
mrd -bin -file $OUTBIN 0x88000000 1801
puts "CAP: dump 完成 -> $OUTBIN，释放 fw"
mwr -force 0x8C3000F8 0
after 200
puts "CAP: 释放后 infer=[scratch 0x8C300000]（应继续自增）"
disconnect
exit
