# _prof_dump.tcl — R11 帧预算探针全量 dump（只读，多轮覆盖帧相位）
# 每轮: tick/SCRATCH[0..31] + JOB_MAC[0..127] + 重叠区[0..10] + JOB_TOT[11..138] + PL拍数×3
# 用法: xsct _prof_dump.tcl <rounds> <间隔ms>  —— 输出 PROF_R<n> 行
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set R [lindex $argv 0]
set GAP [lindex $argv 1]
if {$R eq ""} {set R 8}
if {$GAP eq ""} {set GAP 60}
for {set r 0} {$r < $R} {incr r} {
    set t0 [clock milliseconds]
    set scr [mrd -force 0x8C300000 32]
    puts "PROF_R${r}_SCR $scr"
    set mac [mrd -force 0x8C300400 128]
    puts "PROF_R${r}_MAC0_127 $mac"
    set ovl [mrd -force 0x8C300600 11]
    puts "PROF_R${r}_OVL $ovl"
    set tot [mrd -force 0x8C30062C 128]
    puts "PROF_R${r}_TOT11_138 $tot"
    set pf [mrd -force 0x44A20018 1]
    set sn [mrd -force 0x44A2801C 1]
    set tk [mrd -force 0x44A3001C 1]
    puts "PROF_R${r}_PL PF=$pf SN=$sn TK=$tk"
    set t1 [clock milliseconds]
    puts "PROF_R${r}_DT [expr {$t1-$t0}]ms"
    after $GAP
}
puts "PROF_ALL_DONE"
exit
