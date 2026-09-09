# _live_ck.tcl — 活体终检：GVSP 丢包/水位/DBG48/WD
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "LK: lost(0x10) = [mrd -force 0x44A00010 1]"
puts "LK: 水位(0x84) = [mrd -force 0x44A00084 1]"
puts "LK: 0x88       = [mrd -force 0x44A00088 1]"
puts "LK: DBG48      = [mrd -force 0x44A00048 1]"
puts "LK: WD(0x8C)   = [mrd -force 0x44A0008C 1]"
exit
