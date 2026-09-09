connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x8C078500 0xF800F800
mwr -force 0x8C078504 0xF800F800
puts "P6W: wrote red @bank0 (320..323,240)"
after 100
puts "P6W: readback = [mrd -force 0x8C078500 2]"
puts "P6W: DONE"
exit
