connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "SCRATCH0(infer) = [mrd -force 0x8C300000 1]"
puts "SCRATCH1(frame) = [mrd -force 0x8C300004 1]"
puts "SCRATCH2(ndet)  = [mrd -force 0x8C300008 1]"
puts "SCRATCH4(stage) = [mrd -force 0x8C300010 1]"
after 3000
puts "SCRATCH0(infer+3s) = [mrd -force 0x8C300000 1]"
exit
