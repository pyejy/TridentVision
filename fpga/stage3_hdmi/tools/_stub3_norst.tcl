# _stub3_norst.tcl — 同一次启动内: 不 rst 直接 dow stub3(覆盖旧桩) → 验证写是否恢复
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub3.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "NR: 清邮箱 + 结果区"
mwr -force 0x44A00004 0x0
mwr -force 0x44A00008 0x0
mwr -force 0x44A0000C 0x0
mwr -force 0x00007800 0x0
puts "NR: 不 rst, 直接 dow stub3..."
dow $STUB
puts "NR: PC0 = [rrd pc]"
con
after 400
catch {stop}
after 200
puts "NR: PC = [rrd pc]"
puts "NR: CFG0(DLMB读0x7000)   = [mrd -force 0x44A00004 1]（exp E8807800 类）"
puts "NR: HW(AXI-DDR读blob)    = [mrd -force 0x44A00008 1]（exp 00090000）"
puts "NR: HWO(DLMB写后读0x7800)= [mrd -force 0x44A0000C 1]（exp 12345678）"
puts "NR: LMB 0x7800(MDM视角)  = [mrd -force 0x00007800 1]"
con
after 200
exit
