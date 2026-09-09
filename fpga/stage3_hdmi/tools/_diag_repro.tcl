connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "MB state: [state]"
puts "cfg_guard 0x44A00080: [mrd -force 0x44A00080 1]"
puts "waterline 0x44A00084: [mrd -force 0x44A00084 1]"
puts "fr_state  0x44A00088: [mrd -force 0x44A00088 1]"
puts "dbg48     0x44A00048: [mrd -force 0x44A00048 1]"
puts "lost      0x44A00010: [mrd -force 0x44A00010 1]"
after 3000
puts "--- 3s later ---"
puts "fr_state  0x44A00088: [mrd -force 0x44A00088 1]"
puts "dbg48     0x44A00048: [mrd -force 0x44A00048 1]"
puts "waterline 0x44A00084: [mrd -force 0x44A00084 1]"
exit
