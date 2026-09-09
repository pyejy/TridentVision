connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
puts "DISASM: 0x8F0-0x940:"
puts [mrd -force 0x8F0 22]
puts "DISASM: done"
exit
