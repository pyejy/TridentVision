# diag3_fresh.tcl — uartlite 鉴别（干净会话）：上电→烧 bit→不做任何 rst→halt MB→首事务读 UART
# 用法：板子断电重上电后，cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat diag3_fresh.tcl'
# 目的：鉴别 uartlite 失败是"会话/复位时序伪影"还是"结构性死亡"
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
after 2000
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "DIAG3: MB state = [state]"

# ---- 首事务：uartlite STATUS（0x40600008），空闲应为 00000004 ----
puts "DIAG3: UART STATUS 首读 = [_hexof [mrd -force 0x40600008]]（期望 00000004）"
puts "DIAG3: UART STATUS 二读 = [_hexof [mrd -force 0x40600008]]"
puts "DIAG3: UART RX/TX/CTRL  = [_hexof [mrd -force 0x40600000]] [_hexof [mrd -force 0x40600004]] [_hexof [mrd -force 0x4060000C]]"

# ---- 对照：CFG（M01 AXI-Lite，50M）----
puts "DIAG3: CFG @0x44A00000 = [_hexof [mrd -force 0x44A00000]]"

# ---- 对照：DDR 划痕（确认会话本身健康）----
mwr -force 0x80100000 0x12345678
puts "DIAG3: DDR scratch = [_hexof [mrd -force 0x80100000]]（期望 12345678）"

# ---- UART TX 物理测试：写 TX FIFO 发 'UUU'，盯串口工具 ----
puts "DIAG3: 发 UUU..."
mwr -force 0x40600004 0x55
after 50
mwr -force 0x40600004 0x55
after 50
mwr -force 0x40600004 0x55
puts "DIAG3: 发完。串口收到 UUU = 物理链路 OK"

# ---- 复位敏感性对照：rst -system 后再读 STATUS ----
rst -system
after 1000
stop
after 200
puts "DIAG3: rst -system 后 UART STATUS = [_hexof [mrd -force 0x40600008]]（若变为 00000004=复位时序伪影）"
puts "DIAG3: 完成"
exit
