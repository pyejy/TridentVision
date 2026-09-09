connect
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
puts "POOLCFG_CTRL:"; mrd 0x44A20000
puts "POOLCFG_ID?:";  mrd 0x44A20004
puts "SNAP_CTRL:";    mrd 0x44A28000
puts "SNAP_CYC:";     mrd 0x44A2801C
puts "SCRATCH0:";     mrd 0x8C300000
after 2000
puts "SCRATCH0_b:";   mrd 0x8C300000
puts "POOLCFG_b:";    mrd 0x44A20000
puts "SNAP_b:";       mrd 0x44A28000
cont
disconnect
exit
