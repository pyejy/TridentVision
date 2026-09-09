# _mbhold.tcl — rst 后立即停住 MB 并 Dump LMB 关键区（判 memdata 镜像正确性）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
rst -processor
after 50
if {[catch {stop} e]} { puts "HOLD stop fail: $e" } else { puts "HOLD stopped ok" }
after 200
puts "HOLD PC: [catch {rrd pc} p] $p"
puts "HOLD LMB 0x00-0x3C: [catch {mrd -force 0x0 16} r] $r"
puts "HOLD LMB 0x480-0x4BC: [catch {mrd -force 0x480 16} r] $r"
puts "HOLD LMB 0x7A00: [catch {mrd -force 0x7A00 8} r] $r"
puts "HOLD LMB 0xC000: [catch {mrd -force 0xC000 8} r] $r"
puts "HOLD done (MB left stopped)"
exit
