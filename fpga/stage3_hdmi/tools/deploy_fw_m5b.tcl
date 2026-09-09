# deploy_fw_m5b.tcl — M5b 固件部署：rst → dow 新 elf → con（干净起跑，杜绝缝合怪状态）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
puts "DEPLOY: elf=[file exists $ELF]"
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -processor
after 300
dow $ELF
puts "DEPLOY: dow 完成，con 启动（fw 从 main 干净起跑，infer 重新计数）"
con
after 3000
catch {stop}
puts "DEPLOY: SCRATCH = [mrd -force 0x8C300000 4]"
con
puts "DEPLOY: 完成"
exit
