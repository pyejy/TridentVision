# _opt_probe.tcl — 最小连接探针：targets + 读 TF_STAT/SCRATCH0
connect
targets
after 300
set mb [lindex [targets -filter {name =~ "*MicroBlaze #*"}] 0]
puts "PROBE: mb_target=$mb"
if {$mb ne ""} {
    targets -set $mb
    catch {stop}
    after 200
    puts "PROBE: TF_STAT=[lindex [mrd -force 0x44A00090 1] 1]"
    puts "PROBE: SCRATCH0=[lindex [mrd -force 0x8C300000 1] 1] SCRATCH1=[lindex [mrd -force 0x8C300004 1] 1]"
    con
}
exit
