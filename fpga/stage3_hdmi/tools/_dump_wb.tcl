connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set OUT {C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\cap_debug\sync_check}
puts "DBG48=[mrd -force 0x44A00048] LOST=[mrd -force 0x44A00010]"
mrd -bin -file [file join $OUT wb_b0.bin] 0x8C000000 153600
mrd -bin -file [file join $OUT wb_b1.bin] 0x8C100000 153600
mrd -bin -file [file join $OUT wb_b2.bin] 0x8C200000 153600
puts "dumped 3 banks x 614400B"
exit
