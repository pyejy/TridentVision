# 仅灌 rom_bmp 区（停核灌，灌完由 deploy 复位起跑）
set A_ROM [file normalize [file join [file dirname [info script]] ".." ".." "stage3" "assets" "rom_bmp.bin"]]
puts "ROMBMP: file=[file size $A_ROM] bytes"
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force -bin -file $A_ROM 0x8A000000 56380
puts "ROMBMP: 首4字 = [mrd -force 0x8A000000 4]"
exit
