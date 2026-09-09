connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "--- t0 ---"
puts "CTRL=[lindex [mrd -force 0x44A00000 1] 1] CFG0=[lindex [mrd -force 0x44A00004 1] 1] CYC_TOT=[lindex [mrd -force 0x44A00050 1] 1]"
puts "SCRATCH4=[lindex [mrd -force 0x8C300010 1] 1]"
after 5000
puts "--- t1 (5s later) ---"
puts "CTRL=[lindex [mrd -force 0x44A00000 1] 1] CFG0=[lindex [mrd -force 0x44A00004 1] 1] CYC_TOT=[lindex [mrd -force 0x44A00050 1] 1]"
puts "SCRATCH4=[lindex [mrd -force 0x8C300010 1] 1]"
exit
