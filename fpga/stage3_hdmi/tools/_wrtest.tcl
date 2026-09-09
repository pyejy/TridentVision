connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "=== stop MB (fw idle at FAILED, safe) ==="
stop
after 300
puts "=== JTAG 手写 ROM_ADDR=3072 + 9 golden 字 ==="
mwr -force 0x44A0003C 3072
mwr -force 0x44A00040 0x4
mwr -force 0x44A00040 0x40
mwr -force 0x44A00040 0x20
mwr -force 0x44A00040 0x062728d2
mwr -force 0x44A00040 0x1d
mwr -force 0x44A00040 0x073a7492
mwr -force 0x44A00040 0x2a
mwr -force 0x44A00040 0x04045b42
mwr -force 0x44A00040 0x1a
puts "ROMA(应=0xC09) = [lindex [mrd -force 0x44A0003C 1] 1]"
puts "--- 读回 attn_rom[0..8] (golden: 4 / 40 / 20 / 062728D2 / 1D / 073A7492 / 2A / 04045B42 / 1A) ---"
set n {heads hd kd multQK shQK multPV shPV multPE shPE}
set bad 0
for {set i 0} {$i < 9} {incr i} {
    set a [format "0x44A0%04X" [expr 0x5C + $i*4]]
    set v [lindex [mrd -force $a 1] 1]
    puts "attn_rom\[$i\] [lindex $n $i] = $v"
}
con
exit
