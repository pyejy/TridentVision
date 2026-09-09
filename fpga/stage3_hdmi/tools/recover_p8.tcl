# recover_p8.tcl — burn_p8 中断恢复：验 DDR 三首字 → 补灌 rom3 → 复位 MB → dow fw
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set A_ROM3 [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp3.bin"]]

connect
targets -set -filter {name =~ "*xc7k325t*"}
targets -set -filter {name =~ "*MicroBlaze #*"}

set w  [mrd -force 0x80080000 1]
set r  [mrd -force 0x8A000000 1]
set r3 [mrd -force 0x8A040000 1]
puts "RECP8: W=$w (exp 00295325)  R=$r (exp 00400000)  R3=$r3 (exp 0000008b)"

if {![string match "*0000008b*" $r3]} {
    puts "RECP8: rom3 首字不符，补灌 rom_bmp3..."
    mwr -force -bin -file $A_ROM3 0x8A040000 73617
    puts "RECP8: rom3 补灌后首字 = [mrd -force 0x8A040000 1]"
} else {
    puts "RECP8: rom3 已在位，跳过补灌"
}

puts "RECP8: rst -system / stop / rst -processor"
rst -system
after 800
catch {stop}
after 200
rst -processor
after 200
puts "RECP8: dow elf..."
dow $ELF
puts "RECP8: fw dow 完成，con"
con
after 1500
catch {stop}
puts "RECP8: DBG48 = [mrd -force 0x44A00048 1]"
con
puts "RECP8: 完成（~+100s 后判活）"
exit
