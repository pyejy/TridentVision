# _catch2.tcl — 自启放行瞬间 pristine 取证（在 boot 触发后启动）：轮询 stop 至放行 → 立即读 LMB
connect
set ok 0
for {set i 0} {$i < 300} {incr i} {
    after 500
    catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
    if {![catch {stop} msg]} { set ok 1; break }
}
if {!$ok} { puts "CATCH: 错误 150s 未放行"; exit 1 }
puts "CATCH: 放行！i=${i}（×0.5s）立即取证"
after 50
puts "CATCH PC-at-release: [catch {rrd pc} p] $p"
puts "CATCH LMB 0x00-0x3C: [catch {mrd -force 0x0 16} r] $r"
puts "CATCH LMB 0x480: [catch {mrd -force 0x480 4} r] $r"
puts "CATCH LMB 0x7A00: [catch {mrd -force 0x7A00 4} r] $r"
puts "CATCH LMB 0xC000: [catch {mrd -force 0xC000 8} r] $r"
puts "CATCH TF90: [catch {mrd -force 0x44A00090 1} r] $r"
con
puts "CATCH done（MB 已 con；若镜像完好 fw 应起跑并打印 UART）"
exit
