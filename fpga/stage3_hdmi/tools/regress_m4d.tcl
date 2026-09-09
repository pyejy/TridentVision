# regress_m4d.tcl — M5b 后 134 点回归：重灌静态输入 → 跑 M4D 固件 → dump 两区
# 判据：stage3/tools/check_stage3.py（CHECK_DUMPS=stage3_hdmi/dumps）134/134
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
set INBIN [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
file mkdir $OUT
puts "REGRESS: m4d elf=[file exists $ELFM4D] input=[file exists $INBIN]"

connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300

puts "REGRESS: 灌静态输入区（73728 字 @0x80000000）..."
mwr -bin -file $INBIN 0x80000000 73728

puts "REGRESS: rst -processor + dow M4D elf..."
# 2026-07-24 教训：dow 前必须 rst -processor——重配置后跑飞的 MB 总线接口
# 会带着野状态进固件（引擎 job0 假挂死，STATUS 恒 0）
rst -processor
dow $ELFM4D
con
puts "REGRESS: 跑 60s（当前引擎实测 ~3s/帧，余量充足）..."
after 60000

catch {stop}
after 300
puts "REGRESS: STATUS = [mrd -force 0x44A00000 1]"
puts "REGRESS: dump 输入区..."
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728
puts "REGRESS: dump 激活区..."
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744
con
puts "REGRESS: 完成 -> $OUT"
exit
