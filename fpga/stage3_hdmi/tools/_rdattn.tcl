connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "CTRL  =[lindex [mrd -force 0x44A00000 1] 1]  (bit0 done_sticky / bit1 err)"
puts "CFG0  =[lindex [mrd -force 0x44A00004 1] 1]  HW=[lindex [mrd -force 0x44A00008 1] 1]  HWO=[lindex [mrd -force 0x44A0000C 1] 1]"
puts "ROMA  =[lindex [mrd -force 0x44A0003C 1] 1]  (job58 写完 9 字应为 00000C09)"
puts "CYC_MAC=[lindex [mrd -force 0x44A0004C 1] 1]  CYC_TOT=[lindex [mrd -force 0x44A00050 1] 1]"
puts "DBG1  =[lindex [mrd -force 0x44A00054 1] 1]  (0x54 = {9b0, mst\[2:0\], state\[5:0\], at_m\[6:0\], at_d\[6:0\]})"
puts "DBG2  =[lindex [mrd -force 0x44A00058 1] 1]  (0x58 = {4b0, at_h\[6:0\], at_n\[6:0\], ld_i\[11:0\]})"
puts "--- attn_rom\[0..8\] (golden: 4 / 40 / 20 / 062728D2 / 1D / 073A7492 / 2A / 04045B42 / 1A) ---"
set n {heads hd kd multQK shQK multPV shPV multPE shPE}
for {set i 0} {$i < 9} {incr i} {
    set a [format "0x44A0%04X" [expr 0x5C + $i*4]]
    puts "attn_rom\[$i\] [lindex $n $i] = [lindex [mrd -force $a 1] 1]"
}
puts "SCRATCH4=[lindex [mrd -force 0x8C300010 1] 1]  (jid 或 pp 阶段探针)"
exit
