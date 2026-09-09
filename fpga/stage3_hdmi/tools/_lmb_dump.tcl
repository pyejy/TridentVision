# _lmb_dump.tcl — dump fw 驻留区 LMB 0x0..0xCB00 与 engine 状态
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set OUT   [file join $ROOT "dumps"]
file mkdir $OUT
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "LD: ENG 0x54 = [mrd -force 0x44A00054 1]"
puts "LD: R_CTRL   = [mrd -force 0x44A00000 1]"
puts "LD: dump LMB 0x0..0xCC00（13056 字 ≈51KB）-> lmb_fw_dump.bin"
mrd -bin -file [file join $OUT "lmb_fw_dump.bin"] 0x00000000 13056
con
after 200
puts "LD: done"
exit
