# _abfix.tcl — v2 判决终版：rst(保持) → dow → 验证镜像头 → con → 3s 后读 infer
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "AB rst: [catch {rst -processor} e0] $e0"
after 300
puts "AB dow: [catch {dow $ELF} e2] $e2"
after 300
puts "AB LMB-after-dow 0x0: [catch {mrd -force 0x0 4} r2] $r2"
puts "AB con: [catch {con} e3] $e3"
after 3000
catch {stop}
puts "AB PC-after-3s: [catch {rrd pc} p] $p"
puts "AB SCRATCH(3s): [catch {mrd -force 0x8C300000 4} r3] $r3"
puts "AB TF90: [catch {mrd -force 0x44A00090 1} r4] $r4"
puts "AB DBG48: [catch {mrd -force 0x44A00048 1} r5] $r5"
con
puts "AB done"
exit
