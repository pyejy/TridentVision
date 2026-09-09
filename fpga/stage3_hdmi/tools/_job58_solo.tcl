connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -system
after 2500
catch {stop}
after 300
puts "MB_HALTED"
# ---- 手写 attn_rom[0..8] ----
mwr -force 0x44A0003C 3072
mwr -force 0x44A00040 4
mwr -force 0x44A00040 64
mwr -force 0x44A00040 32
mwr -force 0x44A00040 0x062728D2
mwr -force 0x44A00040 29
mwr -force 0x44A00040 0x073A7492
mwr -force 0x44A00040 42
mwr -force 0x44A00040 0x04045B42
mwr -force 0x44A00040 26
# ---- job58 cfg ----
mwr -force 0x44A00004 0x00000004
mwr -force 0x44A00008 0x00030003
mwr -force 0x44A0000C 0x00030003
mwr -force 0x44A00010 0x00200000
mwr -force 0x44A00014 0x00000000
mwr -force 0x44A00018 0x00000000
mwr -force 0x44A0001C 0x00000002
mwr -force 0x44A00020 0x00000000
mwr -force 0x44A00024 0x00000000
mwr -force 0x44A00028 0x00000000
mwr -force 0x44A0002C 0x0010f810
mwr -force 0x44A00030 0x0010f930
mwr -force 0x44A00034 0x00000000
mwr -force 0x44A00038 0x0010fa50
puts "TOT0=[lindex [mrd -force 0x44A00050 1] 1]"
mwr -force 0x44A00000 1
set done 0
set c 0
for {set i 0} {$i < 200} {incr i} {
    after 25
    set c [lindex [mrd -force 0x44A00000 1] 1]
    if {[expr {$c & 1}]} { set done 1; puts "DONE after [expr {$i*25}]ms (CTRL=$c)"; break }
}
if {!$done} { puts "STILL_LOOPING TOT=[lindex [mrd -force 0x44A00050 1] 1] CTRL=$c" }
exit
