connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
set r [mrd -force 0x8C300000 8]
puts "SCR: $r"
exit
