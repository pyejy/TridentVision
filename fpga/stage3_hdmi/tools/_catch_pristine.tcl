# _catch_pristine.tcl — §34 判别：boot_hw_device 触自启 → 轮询 stop 抓放行瞬间 → 立即读 LMB 头
# 原理：tf 加载期 MB 被门控扣住（零跑飞），放行后几 ms 内 LMB=镜像 pristine 态
connect
puts "CATCH: boot_hw_device 触发 QSPI 自启..."
targets -set -filter {name =~ "*xc7k325t*"}
boot_hw_device
puts "CATCH: 已触发，开始轮询 stop（TF 加载 ~40s 窗口）"
targets -set -filter {name =~ "*MicroBlaze #*"}
set ok 0
for {set i 0} {$i < 60} {incr i} {
    after 1000
    if {![catch {stop} msg]} { set ok 1; break }
    if {($i % 10) == 9} { puts "CATCH: ${i}s 仍扣复位..." }
}
if {!$ok} { puts "CATCH: 错误 60s 未放行"; exit 1 }
puts "CATCH: 放行！i=${i}s 立即取证"
after 100
puts "CATCH PC-at-release: [catch {rrd pc} p] $p"
puts "CATCH LMB 0x00-0x3C: [catch {mrd -force 0x0 16} r] $r"
puts "CATCH LMB 0x480: [catch {mrd -force 0x480 4} r] $r"
puts "CATCH LMB 0x7A00: [catch {mrd -force 0x7A00 4} r] $r"
puts "CATCH LMB 0xC000: [catch {mrd -force 0xC000 8} r] $r"
puts "CATCH TF90: [catch {mrd -force 0x44A00090 1} r] $r"
con
puts "CATCH done（MB 已 con，若镜像好 fw 应起跑）"
exit
