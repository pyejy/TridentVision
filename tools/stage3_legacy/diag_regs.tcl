connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
puts "DIAGR: pc  = [rrd pc]"
puts "DIAGR: r5  = [rrd r5]"
puts "DIAGR: r28 = [rrd r28]"
puts "DIAGR: r30 = [rrd r30]"
puts "DIAGR: r19 = [rrd r19]"
puts "DIAGR: done"
exit
