connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc rd {a} { return [lindex [mrd -force $a 1] 1] }
puts "S15=[rd 0x8C30003C] S16=[rd 0x8C300040] S17=[rd 0x8C300044] S18=[rd 0x8C300048]"
puts "S20camtick=[rd 0x8C300050] S23fin=[rd 0x8C30005C]"
puts "S27rep=[rd 0x8C30006C] S28sift=[rd 0x8C300070] S29amupd=[rd 0x8C300074]"
puts "S16steps_win=[rd 0x8C300040] S17steps_tot=[rd 0x8C300044]"
puts "S21snap=[rd 0x8C300054] S22jobs=[rd 0x8C300058] S24period=[rd 0x8C300060] S25tail=[rd 0x8C300064]"
set t0 [clock milliseconds]
set ta [rd 0x8C300020]
after 5000
set t1 [clock milliseconds]
set tb [rd 0x8C300020]
puts "tick $ta -> $tb  wall [expr {$t1-$t0}] ms"
scan $ta %x va; scan $tb %x vb
puts "MS_PER_TICK=[expr {double($t1-$t0)/($vb-$va)}]"
exit
