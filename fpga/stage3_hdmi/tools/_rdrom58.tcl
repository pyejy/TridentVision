connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "job58 rom v2 stream @0x8A000000+21720*4:"
set base [expr {0x8A000000 + 21720*4}]
set vals [mrd -force [format 0x%08X $base] 12]
set i 0
foreach v $vals { puts "W$i=$v"; incr i }
exit
