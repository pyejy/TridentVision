# prefill_only.tcl — 不重烧 FPGA，仅重灌 DDR 三区（weights/rom/input）
# 背景（2026-07-24 06:30 硅上实锤）：fpga -f 重配置期间 MIG 刷新中断，DDR 权重/rom 区
# 发生大规模 bit 翻转（实测 4KB 窗口 14~16% bit 密度），引擎吃坏权重/坏作业程序 →
# 永不 done → 固件超时 FAILED → 134 点回归全灭。每次烧板后必须重灌或校验！
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat prefill_only.tcl'
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set A_IN  [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
set A_WT  [file normalize [file join $ROOT ".." "stage3" "assets" "mem_weights.bin"]]
set A_ROM [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp.bin"]]
puts "PREFILL: in=[file size $A_IN] wt=[file size $A_WT] rom=[file size $A_ROM]"

connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300

puts "PREFILL: 灌 mem_weights @0x80080000（8042496 字 ≈31MB，JTAG 慢，10~30min）..."
mwr -force -bin -file $A_WT 0x80080000 8042496
puts "PREFILL: weights 首字回读 = [mrd -force 0x80080000 1]（期望 00295325）"

puts "PREFILL: 灌 rom_bmp（稀疏位图压缩流, Phase 1d-E）@0x8A000000（66761 字）..."
mwr -force -bin -file $A_ROM 0x8A000000 66761
puts "PREFILL: rom 首字回读 = [mrd -force 0x8A000000 1]（压缩流, 无固定期望值）"
set A_ROM3 [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp3.bin"]]
puts "PREFILL: 灌 rom_bmp3（v3 差分流, Phase 1d-I）@0x8A040000（73617 字）..."
mwr -force -bin -file $A_ROM3 0x8A040000 73617

puts "PREFILL: 灌 mem_input @0x80000000（73728 字）..."
mwr -force -bin -file $A_IN 0x80000000 73728
puts "PREFILL: input 首字回读 = [mrd -force 0x80000000 1]（期望 00250000）"

con
puts "PREFILL: 完成（未触碰 FPGA 配置；接着跑 regress_m4d.tcl 或 dow 正式固件）"
exit
