connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mrd -bin -file rom_chk.bin 0x8A000000 4096
exit
