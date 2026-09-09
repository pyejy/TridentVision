connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop} s
puts "MB_STOP: $s"
catch {mrd -force 0x44A00090 1} r90
puts "R090: $r90"
exit
