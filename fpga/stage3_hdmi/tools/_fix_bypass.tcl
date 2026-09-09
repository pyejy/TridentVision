connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set ok 0
for {set i 0} {$i < 60} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
puts "FIX: 轮询 ok=$ok（约 [expr {($i+1)*2}]s）"
if {!$ok} { puts "FIX: 120s 未抓到放行窗口"; exit 1 }
mwr -force 0x44A00094 0x2
puts "FIX: bypass=1 写入，读回 [mrd -force 0x44A00094 1]"
puts "FIX: TF_STAT [mrd -force 0x44A00090 1]"
exit
