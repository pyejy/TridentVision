# dump_poolfeed.tcl — 抓产线 pool_feed 输入区 @0x80000000（128KB 覆盖实际用量）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mrd -force -bin -file [file join $ROOT "dumps" "poolfeed.bin"] 0x80000000 73728
puts "DUMPPF: 73728 字（288KB）已抓"
con
exit
