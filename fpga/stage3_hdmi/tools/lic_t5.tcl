# lic_t5.tcl — 终极判定：rst → dow → con 后起步标记是否出现
#   [0x7800]=DEAD0010 出现 → stub 执行了、卡在 KEY 写（MB 主控写亦挂，RTL 必修）
#   [0x7800]=0           → stub 执行机制不可用（转固件注入路径）
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300
mwr -force 0x00007800 0x0
mwr -force 0x00007804 0x0
rst -processor
after 500
dow "tools/_licstub_bad.elf"
puts "T5_LMB0=[lindex [mrd -force 0x00000000 1] 0]"
puts "T5_PC=[lindex [rrd pc] end]"
catch {con -addr 0x0} e
if {$e ne ""} { puts "T5_CON_ADDR_ERR: $e，退回裸 con"; catch {con} }
after 1000
catch {stop}
after 200
puts "T5_PC_END=[lindex [rrd pc] end]"
puts "T5_MARK0=[lindex [mrd -force 0x00007800 1] 0]"
puts "T5_MARK4=[lindex [mrd -force 0x00007804 1] 0]"
catch {puts "T5_STATUS=[mrd 0x44A00200]"}
exit
