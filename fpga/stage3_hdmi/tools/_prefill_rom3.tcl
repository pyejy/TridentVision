set A_ROM3 [file normalize [file join [file dirname [info script]] ".." ".." "stage3" "assets" "rom_bmp3.bin"]]
puts "ROMBMP3: file=[file size $A_ROM3] bytes"
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force -bin -file $A_ROM3 0x8A040000 73617
puts "ROMBMP3: 首2字 = [mrd -force 0x8A040000 2]"
exit
