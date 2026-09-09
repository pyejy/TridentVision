# diag_fw.tcl — 固件/引擎运行状态快查（不停留太久）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "DIAGFW: state=[state]"
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
puts "DIAGFW: STATUS(0x44A00000) = [_hexof [mrd -force 0x44A00000]]"
puts "DIAGFW: ROMA  (0x44A0003C) = [_hexof [mrd -force 0x44A0003C]]"
after 1000
puts "DIAGFW: STATUS(1s 后)      = [_hexof [mrd -force 0x44A00000]]"
puts "DIAGFW: LMB 0x0 = [_hexof [mrd -force 0x0]]（固件在则应=B0000000）"
con
puts "DIAGFW: done"
exit
