# diag6_routing.tcl — 判别"S00 全部转发 M00(DDR)"理论
# 若 0x4060xxxx 实际落在 DDR：写魔法值可读回（RAM 行为）
# 若真是 uartlite：STATUS/CTRL 只读位不应保存魔法值
connect
targets -set -filter {name =~ "*xc7k325t*"}
# bit 已在板上（ILA 版），无需重烧；直接选 MB
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "DIAG6: state=[state]"
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

# T1: uartlite STATUS 地址写魔法值
mwr -force 0x40600008 0xDEADBEEF
puts "DIAG6: 写0x40600008=DEADBEEF, 读回=[_hexof [mrd -force 0x40600008]]"
# T2: TX FIFO 地址
mwr -force 0x40600004 0xA5A5A5A5
puts "DIAG6: 写0x40600004=A5A5A5A5, 读回=[_hexof [mrd -force 0x40600004]]"
# T3: 对照——若理论成立，0x40600008 与 DDR 0x80600008 是同一物理(MIG 低30位)
puts "DIAG6: DDR 0x80600008 读=[_hexof [mrd -force 0x80600008]]（若=DEADBEEF 则别名实锤）"
puts "DIAG6: DDR 0x80600004 读=[_hexof [mrd -force 0x80600004]]（若=A5A5A5A5 同上）"
# T4: CFG 地址同理
mwr -force 0x44A00010 0xCAFEBABE
puts "DIAG6: 写0x44A00010=CAFEBABE, 读回=[_hexof [mrd -force 0x44A00010]]"
puts "DIAG6: DDR 0x84A00010 读=[_hexof [mrd -force 0x84A00010]]"
# 清理现场（把写进 DDR 别名的魔法值清掉，避免污染预灌区）
mwr -force 0x40600008 0x0
mwr -force 0x40600004 0x0
mwr -force 0x44A00010 0x0
puts "DIAG6: 完成"
exit
