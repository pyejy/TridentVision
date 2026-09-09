# diag7_mmu.tcl — 验证 s00_mmu mod-2^30 翻译破坏理论（新 axi_interconnect bit 上）
connect
targets -set -filter {name =~ "*xc7k325t*"}
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

# ① CFG-alias 复验（新 bit）：写 CFG rom_addr，读 DDR 窗口 0x84A0003C
mwr -force 0x44A0003C 0x1234
puts "DIAG7: 写0x44A0003C=0x1234, DDR 0x84A0003C 读=[_hexof [mrd -force 0x84A0003C]]（=00001234 则 CFG 别名实锤）"

# ② MMU miss → DECERR：锚点夹逼 0x50000000
set a [_hexof [mrd -force 0x80100000]]
puts "DIAG7: 锚点 0x80100000=$a"
puts "DIAG7: 读 0x50000000=[_hexof [mrd -force 0x50000000]]（若=锚点则 DECERR-miss 实锤）"
set b [_hexof [mrd -force 0x80200000]]
puts "DIAG7: 锚点2 0x80200000=$b"
puts "DIAG7: 再读 0x50000000=[_hexof [mrd -force 0x50000000]]（若=锚点2 同上）"

# ③ 直接读 uartlite 基址 0x40600000（RX FIFO，真 uartlite 应为 0 或 Received 数据；
#    别名下=DDR phys 0x00600000 内容）
puts "DIAG7: 读 0x40600000=[_hexof [mrd -force 0x40600000]]"
puts "DIAG7: DDR 0x80600000=[_hexof [mrd -force 0x80600000]]（两者相等=别名）"
mwr -force 0x44A0003C 0x0
puts "DIAG7: 完成"
exit
