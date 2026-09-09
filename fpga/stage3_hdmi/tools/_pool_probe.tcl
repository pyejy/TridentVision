connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB_TARGET"; disconnect; exit }
puts "pool_00_ctrl:  [mrd -force 0x44A20000 1]"
puts "pool_04_bank:  [mrd -force 0x44A20004 1]"
puts "pool_08_cam:   [mrd -force 0x44A20008 1]"
puts "pool_0C_dst:   [mrd -force 0x44A2000C 1]"
puts "pool_18_cyc:   [mrd -force 0x44A20018 1]"
disconnect
exit
