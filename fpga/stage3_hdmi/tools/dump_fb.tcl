# dump_fb.tcl — dump 帧缓冲 640x480 RGB565 @0x84000000（153600 个 32b 字 = 614400B）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
file mkdir $OUT
connect
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
after 300
puts "FBDUMP: start..."
mrd -bin -file [file join $OUT "fb_dump.bin"] 0x84000000 153600
puts "FBDUMP: done -> $OUT/fb_dump.bin"
con
exit
