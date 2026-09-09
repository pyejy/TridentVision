connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -processor
after 5000
puts "linkspeed t+5s: DBG48=[lindex [mrd -force 0x44A00048 1] 1]"
after 5000
puts "linkspeed t+10s: DBG48=[lindex [mrd -force 0x44A00048 1] 1]"
con
exit
