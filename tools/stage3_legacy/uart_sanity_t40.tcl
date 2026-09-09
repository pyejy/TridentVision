# uart_sanity_t40.tcl — 教程 40 已知好设计回测：验证板载 USB-UART 物理链路 + COM 口今天是否工作
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat uart_sanity_t40.tcl'
# 预期：串口工具（115200 8N1）看到 helloworld 打印。看到=物理链路 OK，锅在 stage-3 设计；
#       看不到=PC 侧/线/COM/芯片问题，stage-3 的 uartlite 可能是冤枉的。
set T40  [file normalize [file join [file dirname [info script]] ".." ".." "40microblaze_uart_print"]]
set BIT  [file join $T40 "microblaze_uart_print.runs" "impl_1" "design_1_wrapper.bit"]
set ELF  [file join $T40 "microblaze_uart_print.sdk" "helloword" "Debug" "helloword.elf"]
puts "T40: bit=[file exists $BIT] elf=[file exists $ELF]"

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
after 2000
targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 1000
if {[catch {stop} msg]} { puts "T40: stop 豁免（$msg）" }
after 200
puts "T40: MB state = [state]"
dow $ELF
con
puts "T40: helloworld 已启动，盯串口 5 秒..."
after 5000
puts "T40: 完成"
exit
