connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "ALIVE R000 =[mrd -force 0x44A00000 1]"
puts "ALIVE R08C =[mrd -force 0x44A0008C 1]"
puts "ALIVE DBG48=[mrd -force 0x44A00048 1]"
puts "ALIVE S1   =[mrd -force 0x8C300004 1]"
puts "ALIVE WT0  =[mrd -force 0x80080000 1]"
exit
