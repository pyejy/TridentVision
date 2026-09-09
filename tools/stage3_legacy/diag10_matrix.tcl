# diag10_matrix.tcl — 全 LMB 重置协议：uartlite/CFG 真假生死矩阵
connect
targets -set -filter {name =~ "*xc7k325t*"}
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
proc R {a} { return [_hexof [mrd -force $a]] }
proc RESET_LV {} { mrd -force 0x00000100 }

mwr -force 0x00000100 0x11112222
# A: uartlite STATUS 真值（先清 DDR phys 0x00600008）
mwr -force 0x80600008 0x00000000
RESET_LV
puts "DIAG10: A  STATUS 0x40600008=[R 0x40600008]（04=真uartlite / 00=DDR别名 / 11112222=DECERR）"
# B: CFG rom_addr 写——落 CFG 从机还是 DDR？
mwr -force 0x84A0003C 0x00000000
mwr -force 0x44A0003C 0x00000ABC
RESET_LV
puts "DIAG10: B1 CFG 0x44A0003C=[R 0x44A0003C]"
RESET_LV
puts "DIAG10: B2 DDR 0x84A0003C=[R 0x84A0003C]（=00000ABC 则落 DDR；=0 则落真 CFG）"
# C: TX FIFO 写 0x55——落 uartlite(串口出U) 还是 DDR phys 0x00600004？
mwr -force 0x80600004 0x00000000
mwr -force 0x40600004 0x00000055
RESET_LV
puts "DIAG10: C  DDR 0x80600004=[R 0x80600004]（=55 则落 DDR；=0 则落真 uartlite，串口应见 U）"
# D: 0x50000000 读（上次 diag8 疑 DECERR）
RESET_LV
puts "DIAG10: D  读 0x50000000=[R 0x50000000]（=11112222 则 DECERR；其他=DDR phys 0x10000000 真值）"
# E: 0x00600008 直读（diag8 污染嫌疑复验）
RESET_LV
puts "DIAG10: E  读 0x00600008=[R 0x00600008]（=11112222 则 DECERR；=0 则 DDR phys 直通）"
puts "DIAG10: 完成"
exit
