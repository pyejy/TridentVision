# dump_jobloops.tcl — 读 0x8C300100 起的 139 个 per-job 等待环迭代计数
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "JOBLOOPS: begin"
for {set i 0} {$i < 139} {incr i 8} {
    set n [expr {($i + 8 <= 139) ? 8 : (139 - $i)}]
    set addr [expr {0x8C300100 + $i * 4}]
    puts "JOBLOOPS: [format 0x%08X $addr] [mrd -force [format 0x%08X $addr] $n]"
}
puts "JOBLOOPS: end"
con
exit
