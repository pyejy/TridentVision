# poll_fw2.tcl — 线 2 固件状态轮询（STATUS bit0=done_sticky / bit1=err_sticky）
connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
puts "POLL: pc = [rrd pc]"
puts "POLL: STATUS = [mrd -force 0x44A00000 1]"
puts "POLL: ROM_ADDR = [mrd -force 0x44A0003C 1]"
puts "POLL: 线2成功判据 STATUS=0x01（固件尾部为显示死循环，PC 无固定终态）"
exit
