# _rombmp_fullck.tcl — rom_bmp@0x8A000000 全区 66761 字读出比对（量化衰变/损坏）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUTF  [file join $ROOT "dumps" "rombmp_readback.bin"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "FULLCK: dump 66761 字 -> $OUTF"
mrd -bin -file $OUTF 0x8A000000 66761
puts "FULLCK: done size=[file size $OUTF]"
con
after 300
exit
