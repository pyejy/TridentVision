connect
targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 800
catch {stop} sres
puts "STOP_RES: $sres"
after 200
catch {mwr -force 0x44A00094 0x2} wres
puts "BYPASS_WRITE: $wres"
after 300
catch {mrd -force 0x44A00094 1} r94
puts "R094: $r94"
catch {mrd -force 0x44A00090 1} r90
puts "R090: $r90"
exit
