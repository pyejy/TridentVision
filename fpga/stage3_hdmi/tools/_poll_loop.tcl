connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 0} {$i < 12} {incr i} {
    set t [clock seconds]
    set d [mrd -force 0x44A00048 1]
    set w [mrd -force 0x44A0008C 1]
    puts "POLL $i t=$t DBG48=$d WD8C=$w"
    after 3000
}
exit
