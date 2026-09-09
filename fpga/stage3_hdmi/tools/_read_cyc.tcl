connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set T0 [clock milliseconds]
set got 0
while {[clock milliseconds]-$T0 < 30000 && $got < 3} {
    set s [mrd -force 0x8C300010 1]
    set sv [lindex [split [lindex $s 0] ":"] 1]
    scan $sv %x stg
    if {$stg >= 250 && $stg <= 252} {
        puts "SNAPWIN stg=$stg"
        set cyc [mrd -force 0xb638 2]
        foreach ln $cyc { puts "CYC $ln" }
        set ovl [mrd -force 0x8C300600 11]
        foreach ln $ovl { puts "OVL $ln" }
        incr got
        after 400
    }
    after 12
}
puts "READ_CYC_DONE got=$got"
exit
