connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "JOB_LOOPS0=[lindex [mrd -force 0x8C300100 1] 1]"
puts "SCRATCH5=[lindex [mrd -force 0x8C300014 1] 1]"
puts "stage=[lindex [mrd -force 0x8C300010 1] 1] infer=[lindex [mrd -force 0x8C300000 1] 1]"
exit
