connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set OUT {C:\Users\ASUS\Documents\kimi\workspace\TridentVision_auto_work\stage3_hdmi\cap_debug\sync_check}
mrd -bin -file [file join $OUT ddr_b0.bin] 0x8C000000 819200
mrd -bin -file [file join $OUT ddr_b1.bin] 0x8C100000 819200
mrd -bin -file [file join $OUT ddr_b2.bin] 0x8C200000 819200
puts "dumped 3 banks x 640 rows(1280B) "
exit
