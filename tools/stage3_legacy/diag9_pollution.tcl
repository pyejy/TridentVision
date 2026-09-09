# diag9_pollution.tcl — LMB 真实读重置 last-value，判别 DECERR vs 真别名
connect
targets -set -filter {name =~ "*xc7k325t*"}
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
proc R {a} { return [_hexof [mrd -force $a]] }

mwr -force 0x00000100 0x11112222
puts "DIAG9: S1  LMB 0x100 读=[R 0x00000100]（=11112222 则 LMB 真实基线 OK）"
mwr -force 0x80600008 0x00000000
puts "DIAG9: S2  LMB 重置=[R 0x00000100]"
puts "DIAG9: S3  DDR 0x80600008=[R 0x80600008]（=0 则 DDR 清零生效）"
mwr -force 0x80100000 0xAAAA1111
puts "DIAG9: S4  LMB 重置=[R 0x00000100]"
puts "DIAG9: S5  DDR 0x80100000=[R 0x80100000]（=AAAA1111 则 DDR 真实）"
mwr -force 0x40600008 0xCCCC3333
puts "DIAG9: S6  LMB 重置=[R 0x00000100]"
puts "DIAG9: S7  读 0x40600008=[R 0x40600008]（=11112222 则 DECERR；=CCCC3333 则真实/别名；=0 则 uartlite RX）"
puts "DIAG9: S8  LMB 重置=[R 0x00000100]"
puts "DIAG9: S9  DDR 0x80600008=[R 0x80600008]（=CCCC3333 则别名真实；=0 则无别名）"
puts "DIAG9: S10 LMB 重置=[R 0x00000100]"
puts "DIAG9: S11 DDR 0x80100000=[R 0x80100000]（应仍 AAAA1111）"
puts "DIAG9: 完成"
exit
