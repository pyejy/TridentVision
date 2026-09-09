connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 1} {$i <= 3} {incr i} {
    set a [mrd -force 0x8C300000 1]
    after 10000
    set b [mrd -force 0x8C300000 1]
    scan [lindex $a 1] %x va
    scan [lindex $b 1] %x vb
    puts "FPS sample$i: [expr ($vb-$va)/10.0] (delta=[expr $vb-$va]/10s)"
}
exit
