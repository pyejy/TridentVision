# _g4stat.tcl — 只读健康探针：infer cnt / SCRATCH[0..8] / TF_STAT / ENG 忙闲
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "S: g_infer_cnt = [lindex [mrd -force 0x8802FB80 1] 1]"
puts "S: TF_STAT     = [lindex [mrd -force 0x44A00090 1] 1]"
puts "S: ENG(0x54)   = [lindex [mrd -force 0x8C300054 1] 1]"
for {set i 0} {$i <= 8} {incr i} {
    set a [expr {0x8C300000 + $i*4}]
    puts "S: SCRATCH\[$i\] = [lindex [mrd -force $a 1] 1]"
}
con
after 100
exit
