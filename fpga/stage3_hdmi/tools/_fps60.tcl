# _fps60.tcl — P3c fps 三采样：xsct 内部 after 60000（毫秒级），Δinfer/60s，±0.008 精度
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 1} {$i <= 3} {incr i} {
    set a [mrd -force 0x8C300000 1]
    after 60000
    set b [mrd -force 0x8C300000 1]
    scan [lindex $a 1] %x va
    scan [lindex $b 1] %x vb
    set d [expr $vb - $va]
    puts "FPS60 sample$i: delta=$d/60s fps=[format %.3f [expr $d/60.0]] period_ms=[format %.1f [expr 60000.0/$d]]"
}
exit
