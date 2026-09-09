connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "JOBSTAT: [mrd -force 0x83F00100 16]"
puts "FRM: [mrd -force 0x83F00004]"
