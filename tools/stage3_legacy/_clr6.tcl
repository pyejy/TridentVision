connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x83F00018 0x0
puts "CLEARED: [mrd -force 0x83F00018]"
after 8000
puts "AFTER8S: [mrd -force 0x83F00018]"
puts "FRM: [mrd -force 0x83F00004]"
