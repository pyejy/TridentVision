connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc scratch4 {} { set s [mrd -force 0x8C300010 1]; scan [lindex $s 1] %x v; return $v }
set seen259 0
for {set i 0} {$i < 40} {incr i} {
    set s [scratch4]
    if {$s == 259} { set seen259 1 }
    if {$i % 10 == 0} { puts "poll$i stage=$s" }
    after 250
}
puts "SEEN259=$seen259"
exit
