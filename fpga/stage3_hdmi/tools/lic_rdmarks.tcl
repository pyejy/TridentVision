connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 200
puts "RAW_MARKS_BEGIN"
puts [mrd -force 0x00007800 4]
puts "RAW_MARKS_END"
puts [mrd -force 0x00000000 2]
exit
