# check_preload.tcl — 核验 DDR 预灌是否真正落盘（读三区前 4 字，对照文件期望值）
# 用法：cmd /c D:\Xilinx\Vitis\2024.1\bin\xsct.bat check_preload.tcl
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "== input  @0x80000000（期望 00250000 0000004A 00000000 00000000）=="
mrd 0x80000000 4
puts "== weights@0x80080000（期望 00295325 00000000 00000000 00000000）=="
mrd 0x80080000 4
puts "== romblob@0x84000000（期望 00BC835A 0189EAF9 00FCD3CB 0097E0E2）=="
mrd 0x84000000 4
exit
