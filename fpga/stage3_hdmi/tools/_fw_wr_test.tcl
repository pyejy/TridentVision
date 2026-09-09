connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB_TARGET"; disconnect; exit }
mwr -force 0x44A28004 0x88021000
puts "t0_gz: [mrd -force 0x44A28004 1]"
after 3500
puts "t1_gz: [mrd -force 0x44A28004 1]"
puts "t1_ctrl: [mrd -force 0x44A28000 1]"
puts "t1_cyc:  [mrd -force 0x44A2801C 1]"
after 2000
puts "t2_ctrl: [mrd -force 0x44A28000 1]"
puts "t2_cyc:  [mrd -force 0x44A2801C 1]"
disconnect
exit
