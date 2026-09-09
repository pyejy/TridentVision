# _detsprobe.tcl — v4 符号地址取证：dets/ndet/画框现场
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 150
puts "DT crop_active(0xEB7C): [mrd -force 0x0000EB7C 1]"
puts "DT dets_valid(0xEB8C): [mrd -force 0x0000EB8C 1]"
puts "DT latest_bank(0xEB90): [mrd -force 0x0000EB90 1]"
puts "DT s_pp_pending(0xCA48): [mrd -force 0x0000CA48 1]"
puts "DT SCR0..3: [mrd -force 0x8C300000 4]"
puts "DT g_dets(0x88000004) x12: [mrd -force 0x88000004 12]"
puts "DT r9-bound guess: PC now [catch {rrd pc} p] $p"
puts "DT r7: [catch {rrd r7} v] $v"
puts "DT r9: [catch {rrd r9} v] $v"
puts "DT r12: [catch {rrd r12} v] $v"
puts "DT r5: [catch {rrd r5} v] $v"
puts "DT r11: [catch {rrd r11} v] $v"
con
puts "DT done"
exit
