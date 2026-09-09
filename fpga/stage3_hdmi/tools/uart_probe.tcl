connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
puts "PROBE: uartlite STAT(0x40600008) = [mrd -force 0x40600008 1]"
mwr -force 0x40600004 0x55
mwr -force 0x40600004 0x41
mwr -force 0x40600004 0x0D
mwr -force 0x40600004 0x0A
after 200
puts "PROBE: wrote 4 bytes to TX FIFO"
puts "PROBE: STAT after = [mrd -force 0x40600008 1]"
exit
