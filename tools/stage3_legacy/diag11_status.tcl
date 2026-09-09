connect
targets -set -filter {name =~ "*xc7k325t*"}
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
proc R {a} { return [_hexof [mrd -force $a]] }
mwr -force 0x00000100 0x11112222
mrd -force 0x00000100
puts "DIAG11: STATUS 0x40600008=[R 0x40600008]（04=uartlite 活了！）"
mrd -force 0x00000100
puts "DIAG11: CFG 0x44A00010=[R 0x44A00010]（DEAD0004=CFG 活了！）"
puts "DIAG11: 完成"
exit
