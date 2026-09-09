# _stub3_run.tcl — cfg 邮箱桩运行 + 回读 0x44A00004/08/0C + LMB 0x7800
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub3.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x00007800 0x0
rst -processor
after 300
dow $STUB
puts "S3R: PC0 = [rrd pc]"
con
after 400
catch {stop}
after 200
puts "S3R: PC = [rrd pc]"
puts "S3R: CFG0(DLMB读0x7000)   = [mrd -force 0x44A00004 1]（exp E8807800 类）"
puts "S3R: HW(AXI-DDR读blob)    = [mrd -force 0x44A00008 1]（exp 00090000）"
puts "S3R: HWO(DLMB写后读0x7800)= [mrd -force 0x44A0000C 1]（exp 12345678）"
puts "S3R: LMB 0x7800(MDM视角)  = [mrd -force 0x00007800 1]"
con
after 200
exit
