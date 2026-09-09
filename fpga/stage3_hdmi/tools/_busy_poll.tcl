connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "=== JOB_LOOPS[0..138] @0x8C300100 ==="
mrd -force 0x8C300100 139
puts "=== JOB_TOT[0..138] @0x8C300600 ==="
mrd -force 0x8C300600 139
puts "=== S5(sum loops)=[lindex [mrd -force 0x8C300005 1] 1] wait wrong addr ==="
puts "=== S5=[lindex [mrd -force 0x8C300014 1] 1] ==="
puts "=== BUSY POLL START ==="
for {set i 0} {$i < 1600} {incr i} {
    set v [lindex [mrd -force 0x44A00000 1] 1]
    puts "BP [clock milliseconds] $v"
}
puts "=== BUSY POLL END ==="
exit
