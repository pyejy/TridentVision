connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "RES: [mrd -force 0x00007800 4]"
con
after 200
exit
