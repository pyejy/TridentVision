# _opt_fw_reload.tcl — 固件热重启：rst + dow elf + con（DDR 资产不动）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set ELF  [file join $ROOT "fw" "build" "tv3h_fw.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -processor
after 300
dow $ELF
puts "FWR: elf dow 完成，con"
con
exit
