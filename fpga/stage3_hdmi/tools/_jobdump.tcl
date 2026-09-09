# _jobdump.tcl — 定位挂死 job：JOB_LOOPS 非零扫描 + RDMA 寄存器 + 当前 job 推断
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 150
puts "JD RDMA SA/NW/RN/GO/BASE:"
puts "JD [mrd -force 0x44A00100 5]"
puts "JD JOB_LOOPS dump:"
set last -1
for {set j 0} {$j < 139} {incr j} {
    set a [expr {0x8C300100 + $j*4}]
    set v [lindex [mrd -force $a 1] 1]
    scan $v "%x" vv
    if {$vv != 0} { set last $j }
    if {$j < 8 || ($j >= 50 && $j <= 65) || $j > 135} { puts "JD JL[$j]=$v" }
}
puts "JD last_nonzero_jl=$last（当前挂死 job 应为 [expr {$last+1}]）"
puts "JD SCR5(acc_loops): [mrd -force 0x8C300014 1]"
puts "JD R_CTRL: [mrd -force 0x44A00000 1]"
con
puts "JD done"
exit
