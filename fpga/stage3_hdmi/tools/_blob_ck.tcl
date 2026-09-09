# _blob_ck.tcl — 硅上 ROM_BLOB 两个 ATTN 偏移处内容核查 + SCRATCH[30]/[33]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "CK: DDR@21720 (0x8A015360):"
puts "CK: [mrd -force 0x8A015360 12]"
puts "CK: DDR@44261 (0x8A02AC94):"
puts "CK: [mrd -force 0x8A02AC94 12]"
puts "CK: SCRATCH[30] = [mrd -force 0x8C300078 1]"
puts "CK: SCRATCH[33] = [mrd -force 0x8C300084 1]"
puts "CK: SCRATCH[4]  = [mrd -force 0x8C300010 1]"
con
after 300
exit
