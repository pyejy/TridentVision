connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 0} {$i < 139} {incr i} {
    set a1 [expr 0x8C300100 + $i*4]
    set a2 [expr 0x8C300600 + $i*4]
    set l [lindex [mrd -force $a1 1] 1]
    set t [lindex [mrd -force $a2 1] 1]
    puts "JD $i $l $t"
}
exit
