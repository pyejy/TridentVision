connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
rst -processor
after 200
bpadd 0x780
con
for {set i 0} {$i < 50} {incr i} {
    after 100
    set st [state]
    if {[string match "*Stopped*" $st]} break
}
puts "DIAGST: state = [state]"
puts "DIAGST: pc = [rrd pc]"
puts "DIAGST: r8(地址) = [rrd r8]"
puts "DIAGST: r10(数据) = [rrd r10]"
puts "DIAGST: 单步前 CFG0 = [mrd -force 0x44A00004 1]"
stp
after 100
puts "DIAGST: pc after stp = [rrd pc]"
puts "DIAGST: ESR = [rrd esr]"
puts "DIAGST: 单步后 CFG0 = [mrd -force 0x44A00004 1]"
catch {bpremove 0}
puts "DIAGST: done"
exit
