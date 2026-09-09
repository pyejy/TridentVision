# _ldrate.tcl — 密采 ld_i/cyc_tot/state 测 AT_LD 真实速率 + 读 attn_rom[0..2]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
proc rd {a} { return [lindex [mrd -force $a 1] 1] }
puts "LR: attn_rom0(heads) = [rd 0x44A0005C]"
puts "LR: attn_rom1(hd)    = [rd 0x44A00060]"
puts "LR: attn_rom2(kd)    = [rd 0x44A00064]"
puts "LR: CFG0(0x04) = [rd 0x44A00004]  HW(0x08) = [rd 0x44A00008]  HWO(0x0C) = [rd 0x44A0000C]"
set prev_tot [rd 0x44A00050]
set prev_ld  [expr {[rd 0x44A00058] & 0xFFF}]
scan $prev_tot %x pt
for {set i 0} {$i < 30} {incr i} {
    set s54 [rd 0x44A00054]
    set tot [rd 0x44A00050]
    set ld  [expr {[rd 0x44A00058] & 0xFFF}]
    scan $tot %x t
    set dtot [expr {($t - $pt) & 0xFFFFFFFF}]
    set dld  [expr {($ld - $prev_ld) & 0xFFF}]
    puts "LR: i=$i dtot=$dtot dld=$dld ld=$ld s54=$s54"
    set pt $t
    set prev_ld $ld
}
con
after 300
exit
