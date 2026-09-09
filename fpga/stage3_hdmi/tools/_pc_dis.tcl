connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
set pc [lindex [rrd pc] 1]
puts "PC_IS=$pc"
catch {puts "DIS: [dis $pc 12]"} e
puts "DISERR=$e"
puts "R3=[rrd r3]"
puts "R4=[rrd r4]"
puts "R14=[rrd r14]"
exit
