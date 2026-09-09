proc dumpregs {tag} {
    puts "DSAND $tag r6  = [rrd r6]"
    puts "DSAND $tag r7  = [rrd r7]"
    puts "DSAND $tag r8  = [rrd r8]"
    puts "DSAND $tag r10 = [rrd r10]"
    puts "DSAND $tag r25 = [rrd r25]"
    puts "DSAND $tag r27 = [rrd r27]"
    puts "DSAND $tag r12 = [rrd r12]"
    puts "DSAND $tag r3  = [rrd r3]"
}
connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
rst -processor
after 200
bpadd 0x700
bpadd 0x728
con
for {set i 0} {$i < 100} {incr i} {
    after 100
    set st [state]
    if {[string match "*Stopped*" $st]} break
}
puts "DSAND: hit1 [state] pc=[rrd pc]"
dumpregs BEFORE
con
for {set i 0} {$i < 200} {incr i} {
    after 100
    set st [state]
    if {[string match "*Stopped*" $st]} break
}
puts "DSAND: hit2 [state] pc=[rrd pc]"
dumpregs AFTER
catch {bpremove 0}
catch {bpremove 1}
puts "DSAND: done"
exit
