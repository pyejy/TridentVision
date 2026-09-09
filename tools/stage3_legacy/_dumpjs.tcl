connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mrd -bin -file jobstat_wg1.bin 0x83F00100 170
puts "DUMPED"
