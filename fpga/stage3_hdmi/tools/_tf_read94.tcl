connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "R090 =[mrd -force 0x44A00090 1]"
puts "R094 =[mrd -force 0x44A00094 1]"
puts "R08C =[mrd -force 0x44A0008C 1]"
exit
