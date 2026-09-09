# _grab4.tcl — N=5 第5轮自启板上的全链确认：
#   验 blob hdr → 零 rst dow tv3h_fw.elf → con 前预设 SCRATCH[7]=4(禁crop)
#   + 清零 g_infer_cnt(.ddrbss 不被 crt0 清,强制 boot CPU 全量装载路径)
#   + 灌静态输入 → 15s → dump input/act → 复判 134
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
set INBIN [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "G4: blob hdr = [lindex [mrd -force 0x8A015360 1] 1]（exp 00090000）"
puts "G4: TF_STAT  = [mrd -force 0x44A00090 1]"
puts "G4: dow $ELF （零 rst）..."
dow $ELF
puts "G4: 预设 SCRATCH[7]=4（禁 crop）+ g_infer_cnt=0 + 灌输入"
mwr -force 0x8C30001C 0x4
mwr -force 0x8802FB80 0x0
mwr -force -bin -file $INBIN 0x80000000 73728
puts "G4: 输入首字 = [lindex [mrd -force 0x80000000 1] 1]（exp 00250000）"
con
after 15000
catch {stop}
after 200
puts "G4: 15s后 输入首字 = [lindex [mrd -force 0x80000000 1] 1]（应仍 00250000）"
puts "G4: SCRATCH[4]  = [mrd -force 0x8C300010 1]（exp 0x103 pp_finish）"
puts "G4: g_infer_cnt = [mrd -force 0x8802FB80 1]"
puts "G4: dump 输入区..."
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728
puts "G4: dump 激活区（885744 字）..."
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744
con
after 200
puts "G4: done"
exit
