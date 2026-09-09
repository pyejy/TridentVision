# _grab3.tcl — 禁 crop（SCRATCH[7]=4）+ 重灌输入 + 等帧 + 重 dump
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
set INBIN [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x8C30001C 0x4
puts "G3: SCRATCH[7] = [lindex [mrd -force 0x8C30001C 1] 1]（exp 4=crop 禁）"
puts "G3: 重灌静态输入..."
mwr -force -bin -file $INBIN 0x80000000 73728
puts "G3: 输入首字 = [lindex [mrd -force 0x80000000 1] 1]（exp 00250000）"
con
after 15000
catch {stop}
after 200
puts "G3: 15s后 输入首字 = [lindex [mrd -force 0x80000000 1] 1]（应仍 00250000）"
puts "G3: SCRATCH[4]  = [mrd -force 0x8C300010 1]"
puts "G3: g_infer_cnt = [mrd -force 0x8802FB80 1]"
puts "G3: dump 输入区..."
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728
puts "G3: dump 激活区（885744 字）..."
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744
con
after 200
puts "G3: done"
exit
