connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set T0 [clock milliseconds]
set got 0
while {[clock milliseconds]-$T0 < 30000 && $got < 3} {
    set s [mrd -force 0x8C300010 1]
    if {[regexp {: *([0-9A-Fa-f]{8})} $s -> hexv]} {
        scan $hexv %x stg
        if {$stg >= 250 && $stg <= 252} {
            puts "SNAPWIN stg=$stg"
            set ovl [mrd -force 0x8C300600 11]
            foreach ln [split $ovl "\n"] { puts "OVL $ln" }
            incr got
            after 500
        }
    }
    after 12
}
puts "READ_OVL_DONE got=$got"
exit
