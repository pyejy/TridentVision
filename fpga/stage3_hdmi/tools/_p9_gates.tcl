# _p9_gates.tcl — P9 板上闸门一把读：JOBTOT+JOBLEN 139 字、lost、guard、水位、SCRATCH[31]/[33]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 0} {$i < 139} {incr i} {
    set a1 [expr 0x8C300100 + $i*4]
    set a2 [expr 0x8C300600 + $i*4]
    set l [lindex [mrd -force $a1 1] 1]
    set t [lindex [mrd -force $a2 1] 1]
    puts "JD $i $l $t"
}
puts "LOST 0x44A00010 = [mrd -force 0x44A00010 1]"
puts "GUARD 0x44A00080 = [mrd -force 0x44A00080 1]"
puts "WATER 0x44A00084 = [mrd -force 0x44A00084 1]"
puts "SCRATCH31 0x8C30007C = [mrd -force 0x8C30007C 1]"
puts "SCRATCH33 0x8C300084 = [mrd -force 0x8C300084 1]"
exit
