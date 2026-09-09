connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB_TARGET"; disconnect; exit }
for {set k 0} {$k < 8} {incr k} {
  puts "s$k: cyc=[mrd -force 0x44A2801C 1] ctrl=[mrd -force 0x44A28000 1]"
  after 1300
}
disconnect
exit
