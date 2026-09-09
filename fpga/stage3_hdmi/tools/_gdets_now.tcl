connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB"; disconnect; exit }
puts "live_infer: [mrd -force 0x8C300000 1]"
puts "live_stage: [mrd -force 0x8C300010 1]"
puts "live_gdets: [mrd -force 0x88000000 8]"
disconnect
exit
