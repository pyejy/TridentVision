connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "QSTAT: WD(0x8C)=[mrd -force 0x44A0008C 1]"
puts "QSTAT: DBG48  =[mrd -force 0x44A00048 1]"
puts "QSTAT: S1     =[mrd -force 0x8C300004 1]"
puts "QSTAT: CAMPWR =[mrd -force 0x44A00044 1]"
exit
