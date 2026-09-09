# diag8_decode.tcl — 无 MMU 新 bit 上判定：译码存在？还是纯 30 位截断直通 MIG？
connect
targets -set -filter {name =~ "*xc7k325t*"}
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

# A: 0x50000000 是否仍 DECERR（非零锚点）
mwr -force 0x80100000 0xAAAA1111
puts "DIAG8: 锚点写 0x80100000=AAAA1111, 读回=[_hexof [mrd -force 0x80100000]]"
puts "DIAG8: 读 0x50000000=[_hexof [mrd -force 0x50000000]]（=AAAA1111 则 DECERR 译码存在；=其他则直通）"
# B: 0x50000000 可写性——写魔法值，经 0x90000000（phys 0x10000000 视图）回读
mwr -force 0x50000000 0xBBBB2222
puts "DIAG8: 写 0x50000000=BBBB2222, 0x90000000 读=[_hexof [mrd -force 0x90000000]]（=BBBB2222 则 0x5xxxxxxx 也是 DDR 别名=无译码）"
# C: 30 位截断三读：写 0x40600008，从 0x80600008 / 0xC0600008 / 0x00600008 三处读
mwr -force 0x40600008 0xCCCC3333
puts "DIAG8: 写 0x40600008=CCCC3333"
puts "DIAG8: 读 0x80600008=[_hexof [mrd -force 0x80600008]]"
puts "DIAG8: 读 0xC0600008=[_hexof [mrd -force 0xC0600008]]（=CCCC3333 则高位完全无效=30 位截断）"
puts "DIAG8: 读 0x00600008=[_hexof [mrd -force 0x00600008]]（=CCCC3333 同上；LMB 外）"
# 清理
mwr -force 0x40600008 0x0
mwr -force 0x50000000 0x0
mwr -force 0x80100000 0x0
puts "DIAG8: 完成"
exit
