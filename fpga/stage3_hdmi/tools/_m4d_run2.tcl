# _m4d_run2.tcl — M4D 回归第二轮：不 rst（07-29 教训：rst -processor+dow 挂死）
# 直接 stop→dow(M4D elf)→con→60s→dump。输入区已在 regress_m4d.tcl 轮灌好（DDR 抗衰变幸存）。
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "M4D2: dow..."
dow $ELFM4D
puts "M4D2: dow ok, con"
con
after 60000
catch {stop}
after 300
puts "M4D2: STATUS = [mrd -force 0x44A00000 1]"
puts "M4D2: SCRATCH08 = [mrd -force 0x8C300000 8]"
puts "M4D2: dump 输入区..."
mrd -bin -file [file join $OUT "input_dump.bin"] 0x80000000 73728
puts "M4D2: dump 激活区..."
mrd -bin -file [file join $OUT "act_dump.bin"] 0x82000000 885744
con
puts "M4D2: 完成"
exit
