connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "DUMP1: 0x8A000000 x56380 -> ddr_rom1_dump.bin"
mrd -force -bin -file C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3_hdmi/tools/ddr_rom1_dump.bin 0x8A000000 56380
puts "DUMP2: 0x8A040000 x73617 -> ddr_rom3_dump.bin"
mrd -force -bin -file C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3_hdmi/tools/ddr_rom3_dump.bin 0x8A040000 73617
puts "DUMP_DONE"
exit
