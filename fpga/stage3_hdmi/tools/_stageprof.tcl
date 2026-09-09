connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 0} {$i < 40} {incr i} {
    set s [mrd -force 0x8C300010 1]
    scan [lindex $s 1] %x v
    puts "STG $v"
    after 250
}
exit
