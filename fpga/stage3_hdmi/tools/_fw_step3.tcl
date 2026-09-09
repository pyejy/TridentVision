connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop} s
puts "STEP3: stop=$s"
dow "../fw/build/tv3h_fw.elf"
puts "STEP3: dow ok"
con
after 2500
catch {stop}
puts "STEP3: SCRATCH=[mrd -force 0x8C300000 4]"
con
puts "STEP3: done"
exit
