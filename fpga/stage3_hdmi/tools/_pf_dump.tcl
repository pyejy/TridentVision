connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set vals [mrd -force 0x8C300600 139]
puts "JOBTOT_RAW_BEGIN"
foreach v $vals { puts $v }
puts "JOBTOT_RAW_END"
exit
