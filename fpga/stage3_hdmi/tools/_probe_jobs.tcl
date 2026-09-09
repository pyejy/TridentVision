connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "SCRATCH_BEGIN"
puts [mrd -force 0x8C300000 8]
puts "JOB_LOOPS_BEGIN"
puts [mrd -force 0x8C300100 139]
puts "JOB_TOT_BEGIN"
puts [mrd -force 0x8C300600 139]
puts "JOB_MAC_BEGIN"
puts [mrd -force 0x8C300400 139]
exit
