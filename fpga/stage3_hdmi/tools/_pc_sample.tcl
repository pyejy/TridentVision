connect
targets -set -filter {name =~ "*MicroBlaze #*"}
# 伪随机间隔 47..223ms (LCG), 160 样本, 破帧相位锁定
set seed 12345
set T0 [clock milliseconds]
for {set i 0} {$i < 160} {incr i} {
    catch {stop}
    set pc [lindex [rrd pc] 1]
    catch {resume}
    puts "PC [clock milliseconds] $pc"
    set seed [expr {($seed * 1103515245 + 12345) % 2147483648}]
    after [expr {47 + ($seed >> 16) % 177}]
}
puts "SAMPLE_DONE n=160 span=[expr {[clock milliseconds]-$T0}]ms"
exit
