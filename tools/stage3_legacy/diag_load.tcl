connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
rst -processor
after 200
bpadd 0x6f8
con
for {set i 0} {$i < 100} {incr i} {
    after 100
    set st [state]
    if {[string match "*Stopped*" $st]} break
}
puts "DIAGLD: state = [state]"
puts "DIAGLD: pc = [rrd pc]"
puts "DIAGLD: r28(jid) = [rrd r28]"
puts "DIAGLD: r4(描述符指针) = [rrd r4]"
puts "DIAGLD: r8(w0) = [rrd r8]"
puts "DIAGLD: r6(w1) = [rrd r6]"
puts "DIAGLD: r22(w2) = [rrd r22]"
puts "DIAGLD: r24(w4) = [rrd r24]"
puts "DIAGLD: r23(w5) = [rrd r23]"
puts "DIAGLD: r29(rom_off) = [rrd r29]"
puts "DIAGLD: r3(rom_base) = [rrd r3]"
puts "DIAGLD: LMB 0x16EC = [mrd -force 0x16EC 6]"
catch {bpremove 0}
puts "DIAGLD: done"
exit
