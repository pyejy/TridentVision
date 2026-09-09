# dump_cambanks.tcl — M5b：dump 相机三 bank 全帧（153600 字 = 614400B each）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
file mkdir $OUT
connect
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
after 300
puts "CAMDUMP: bank0..."
mrd -bin -file [file join $OUT "cambank0.bin"] 0x8C000000 153600
puts "CAMDUMP: bank1..."
mrd -bin -file [file join $OUT "cambank1.bin"] 0x8C100000 153600
puts "CAMDUMP: bank2..."
mrd -bin -file [file join $OUT "cambank2.bin"] 0x8C200000 153600
puts "CAMDUMP: done"
con
exit
