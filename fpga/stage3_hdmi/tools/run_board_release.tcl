# run_board_release.tcl — 复刻 7-23 18:13 通过的完整流程（烧发布 bit + 全预灌 + rst + dow M4D）
# 用于二分定位"引擎 job0 挂死"：bit/数据/固件/流程四者全同昨日 → 若仍挂 = 板级状态漂移
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "bit_release" "stage3_hdmi_top_release_m4d.bit"]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
set A_IN  [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
set A_WT  [file normalize [file join $ROOT ".." "stage3" "assets" "mem_weights.bin"]]
set A_ROM [file normalize [file join $ROOT ".." "stage3" "assets" "rom_blob.bin"]]
puts "RBR: bit=[file exists $BIT] elf=[file exists $ELF]"

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RBR: fpga 烧录完成"
after 2000

targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 1000
catch {stop}
after 200

puts "RBR: 灌 mem_weights..."
mwr -force -bin -file $A_WT 0x80080000 8042496
puts "RBR: weights 首字 = [mrd -force 0x80080000 1]（期望 00295325）"
puts "RBR: 灌 rom_blob..."
mwr -force -bin -file $A_ROM 0x8A000000 344082
puts "RBR: rom 首字 = [mrd -force 0x8A000000 1]（期望 00BC835A）"
puts "RBR: 灌 mem_input..."
mwr -force -bin -file $A_IN 0x80000000 73728
puts "RBR: input 首字 = [mrd -force 0x80000000 1]（期望 00250000）"

rst -processor
dow $ELF
puts "RBR: elf 下载完成，con，跑 90s..."
con
after 90000
catch {stop}
after 300
puts "RBR: STATUS = [mrd -force 0x44A00000 1]（期望 00000001）"
set OUT [file join $ROOT "dumps"]
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744
puts "RBR: dump 完成 -> check_stage3.py"
con
exit
