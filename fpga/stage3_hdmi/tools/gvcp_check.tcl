# gvcp_check.tcl — M5b GVCP/g2d 判活：三 bank 两轮采样（间隔 ~3s），验证流在写且在动
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat gvcp_check.tcl'
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
file mkdir $OUT
connect
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
after 300

# 第一轮：三 bank 各取前 64 字（256B，覆盖首行头 2 个 beat）
puts "GVCPCHK: round1..."
mrd -bin -file [file join $OUT "cam_b0_r1.bin"] 0x8C000000 64
mrd -bin -file [file join $OUT "cam_b1_r1.bin"] 0x8C100000 64
mrd -bin -file [file join $OUT "cam_b2_r1.bin"] 0x8C200000 64

con
after 3000
catch {stop}
after 300

# 第二轮：同地址复采（判"在动"）
puts "GVCPCHK: round2..."
mrd -bin -file [file join $OUT "cam_b0_r2.bin"] 0x8C000000 64
mrd -bin -file [file join $OUT "cam_b1_r2.bin"] 0x8C100000 64
mrd -bin -file [file join $OUT "cam_b2_r2.bin"] 0x8C200000 64

# 帧中偏移抽点（第 240 行首，bank0，验证整帧写入深度）
mrd -bin -file [file join $OUT "cam_b0_mid.bin"] 0x8C04B000 64

con
puts "GVCPCHK: done -> $OUT/cam_b*.bin"
exit
