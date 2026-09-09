connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set t0 [clock milliseconds]
set prevstage -1
set previnfer -1
puts "t_ms infer frame stage"
for {set i 0} {$i < 500} {incr i} {
    set r [mrd -force 0x8C300000 8]
    set t [expr {[clock milliseconds] - $t0}]
    set vals [regexp -all -inline {[0-9A-Fa-f]{8}} $r]
    set infer [lindex $vals 1]
    set frame [lindex $vals 2]
    set stage [lindex $vals 5]
    scan $infer %x vi; scan $stage %x vs; scan $frame %x vf
    if {$vs != $prevstage || $vi != $previnfer} {
        puts "$t $vi $vf $vs"
        set prevstage $vs
        set previnfer $vi
    }
    after 15
}
exit
