connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
bpadd 0x780
con
for {set i 0} {$i < 100} {incr i} {
    after 100
    set st [state]
    if {[string match "*Stopped*" $st]} break
}
puts "DIAGS2: state = [state]"
puts "DIAGS2: pc = [rrd pc]"
puts "DIAGS2: r28(jid) = [rrd r28]"
puts "DIAGS2: r30(倒数) = [rrd r30]"
puts "DIAGS2: r4(描述符指针) = [rrd r4]"
puts "DIAGS2: r10(CFG0值) = [rrd r10]"
puts "DIAGS2: STATUS = [mrd -force 0x44A00000 1]"
puts "DIAGS2: ROM_ADDR = [mrd -force 0x44A0003C 1]"
catch {bpremove 0}
puts "DIAGS2: done"
exit
