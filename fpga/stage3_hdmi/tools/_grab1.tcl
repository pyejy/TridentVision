# _grab1.tcl — 灌输入 + 等帧 + 状态确认（dump 前置）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set INBIN [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "G1: 灌静态输入 73728 字 @0x80000000..."
mwr -force -bin -file $INBIN 0x80000000 73728
puts "G1: 输入首字 = [lindex [mrd -force 0x80000000 1] 1]"
con
after 12000
catch {stop}
after 200
puts "G1: SCRATCH[4]  = [mrd -force 0x8C300010 1]"
puts "G1: g_infer_cnt = [mrd -force 0x8802FB80 1]"
puts "G1: ENG 0x54    = [mrd -force 0x44A00054 1]"
puts "G1: ATTN[0]     = [mrd -force 0x44A0005C 1]"
con
after 8000
catch {stop}
after 200
puts "G1: 8s后 SCRATCH[4]  = [mrd -force 0x8C300010 1]"
puts "G1: 8s后 g_infer_cnt = [mrd -force 0x8802FB80 1]"
con
after 200
puts "G1: done（保持运行）"
exit
