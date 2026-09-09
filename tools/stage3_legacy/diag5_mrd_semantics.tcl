# diag5_mrd_semantics.tcl — 摸清 XSCT mrd 对 DECERR/失败事务的返回语义
# 方法：用 DDR 已知值做"锚点"，夹逼观察外设/未映射地址的读返回值
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat diag5_mrd_semantics.tcl'
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
proc _r {addr} { set rc [catch {mrd -force $addr} m]; if {$rc} { return "ERR" }; return [_hexof $m] }

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
after 2000
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "DIAG5: MB state = [state]"

mwr -force 0x80100000 0xAAAA0001
puts "DIAG5: A1 DDR锚点写AAAA0001, 读回=[_r 0x80100000]"
puts "DIAG5: A2 未映射0x50000000 = [_r 0x50000000]  <-- 若=AAAA0001则失败返回上次成功值"
puts "DIAG5: A3 未映射0x50000000 = [_r 0x50000000]  (二读)"

mwr -force 0x80100000 0xBBBB0002
puts "DIAG5: B1 DDR锚点改写BBBB0002, 读回=[_r 0x80100000]"
puts "DIAG5: B2 未映射0x50000000 = [_r 0x50000000]  <-- 若=BBBB0002实锤缓存语义"
puts "DIAG5: B3 UART STATUS     = [_r 0x40600008]  <-- 区分:BBBB0002=同失败 / 4=活 / 0=?"
puts "DIAG5: B4 UART STATUS二读 = [_r 0x40600008]"
puts "DIAG5: B5 CFG default     = [_r 0x44A00010]  <-- DEAD0004=cfg活"

mwr -force 0x80100000 0xCCCC0003
puts "DIAG5: C1 DDR锚点改写CCCC0003, 读回=[_r 0x80100000]"
puts "DIAG5: C2 UART STATUS     = [_r 0x40600008]"
puts "DIAG5: C3 CFG default     = [_r 0x44A00010]"
puts "DIAG5: 完成"
exit
