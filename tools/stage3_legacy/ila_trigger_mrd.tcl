# ila_trigger_mrd.tcl — 被 grab_ila_uart.tcl exec 调用：halt MB 后发一组 uartlite/CFG 事务
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "TRIG: MB state = [state]"
# uartlite:STATUS 读×2 → TX 写 → STATUS 读（覆盖 AR/R 与 AW/W/B 两类事务）
mrd -force 0x40600008
mrd -force 0x40600008
mwr -force 0x40600004 0x55
mrd -force 0x40600008
# CFG:default 分支读 + ROM_ADDR 写读回环
mrd -force 0x44A00010
mwr -force 0x44A0003C 0x00000001
mrd -force 0x44A0003C
puts "TRIG: 事务已发完"
exit
