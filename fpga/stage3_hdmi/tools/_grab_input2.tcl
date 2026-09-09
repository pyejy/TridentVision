# _grab_input2.tcl — stage=259(pp_finish 完成持留)时停核 dump 引擎输入区
# 产出: ../dumps/live_dark.bin (73728 字 = 96×96×8字/像素, w0=R|G<<16 w1=B)
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
proc rd32 {addr} {
    set r [mrd -force $addr]
    if {[regexp {: *([0-9A-Fa-f]{8})} $r -> v]} { return 0x$v }
    error "mrd parse fail @ $addr: $r"
}
set OUT [file normalize [file join [file dirname [info script]] ".." "dumps"]]
set i0 [rd32 0x8C300000]
after 5000
set i1 [rd32 0x8C300000]
puts "GRAB2: infer 5s 增量 = [expr {$i1 - $i0}] ($i0 -> $i1)"
set t0 [clock seconds]
while {[rd32 0x8C300010] != 259} {
    after 100
    if {[clock seconds] - $t0 > 30} { puts "GRAB2: 等259超时 st=[rd32 0x8C300010]"; exit 1 }
}
puts "GRAB2: stage=259, stop+dump"
stop
after 200
mrd -bin -file [file join $OUT "live_dark.bin"] 0x80000000 73728
puts "GRAB2: 头2字 = [mrd -force 0x80000000 2]"
con
after 200
puts "GRAB2: done st=[rd32 0x8C300010]"
exit
