connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB_TARGET"; disconnect; exit }
foreach off {00 04 08 0C 10 14 18 1C 20 24} {
  puts "off_$off: [mrd -force 0x44A280$off 1]"
}
puts "again_1C: [mrd -force 0x44A2801C 1]"
puts "again_00: [mrd -force 0x44A28000 1]"
puts "again_1C: [mrd -force 0x44A2801C 1]"
disconnect
exit
