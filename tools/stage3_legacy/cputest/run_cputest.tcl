connect
targets -set -filter {name =~ "*xc7k325t*"}
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
# 清零结果区
mwr -force 0x200 0x0 9
dow test_cpu.elf
puts "CPUTEST: dow 完成"
rwr pc 0x0
con
after 300
catch {stop}
after 100
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
puts "CPUTEST: RPT\[8\] 标记   =[_hexof [mrd -force 0x220]]（B0B0B0B0=开跑 / D0D0D0D0=全完成）"
puts "CPUTEST: RPT\[0\] 进度   =[_hexof [mrd -force 0x200]]（A1..A5=通过到第几步）"
puts "CPUTEST: RPT\[1\] STATUS =[_hexof [mrd -force 0x204]]（期望 00000004）"
puts "CPUTEST: RPT\[2\] CFGdef =[_hexof [mrd -force 0x208]]（期望 DEAD0004）"
puts "CPUTEST: RPT\[3\] romadr =[_hexof [mrd -force 0x20C]]（期望 000005A5）"
puts "CPUTEST: PC=[state]"
puts "CPUTEST: 完成"
exit
