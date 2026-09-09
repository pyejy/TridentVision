connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "MB state: [state]"
puts "lost 0x44A00010: [mrd -force 0x44A00010 1]"
for {set i 1} {$i <= 4} {incr i} {
    set d48 [lindex [mrd -force 0x44A00048 1] 1]
    set w84 [lindex [mrd -force 0x44A00084 1] 1]
    set s88 [lindex [mrd -force 0x44A00088 1] 1]
    set inf [lindex [mrd -force 0x8C300000 1] 1]
    set tck [lindex [mrd -force 0x8C300020 1] 1]
    puts "sample$i: DBG48=$d48 water=$w84 fr=$s88 infer=$inf tick=$tck"
    after 1000
}
exit
