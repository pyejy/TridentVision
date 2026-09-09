# _opt_bisect.tcl — SCRATCH[7] bisect 分档测 fps（每档 25s 墙钟窗）
# bit0=旁路snapshot bit1=跳finish bit2=禁crop bit3=跳stamp bit4=poll降频 bit6=裸等待环
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "BS: SCRATCH7 初值 = [lindex [mrd -force 0x8C30001C 1] 1]"
foreach cfg {8 1 2 4 16 15 64} {
    mwr -force 0x8C30001C $cfg
    after 300
    set a [lindex [mrd -force 0x8C300000 1] 1]
    scan $a %x i0
    set t0 [clock milliseconds]
    con
    after 25000
    catch {stop}
    after 200
    set b [lindex [mrd -force 0x8C300000 1] 1]
    scan $b %x i1
    set t1 [clock milliseconds]
    set dt [expr {($t1-$t0)/1000.0}]
    puts [format "BS: cfg=%02x fps=%.3f (infer %d->%d, %.1fs)" $cfg [expr {($i1-$i0)/$dt}] $i0 $i1 $dt]
}
mwr -force 0x8C30001C 0x0
puts "BS: 恢复 SCRATCH[7]=0"
con
exit
