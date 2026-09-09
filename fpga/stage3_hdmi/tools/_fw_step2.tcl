connect
targets -set -filter {name =~ "*MicroBlaze #*"}
rst -processor
after 300
catch {stop} s
puts "STEP: stop=$s"
dow "../fw/build/tv3h_fw.elf"
puts "STEP: dow ok"
con
after 2500
catch {stop}
puts "STEP: SCRATCH=[mrd -force 0x8C300000 4]"
con
puts "STEP: done"
exit
