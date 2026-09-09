# _eng_diag.tcl — 引擎挂起二分实验:
#   读 R_CTRL/done_sticky + cyc_mac(0x4C)/cyc_tot(0x50) 判断 fw 起的 job 是否被引擎注册
#   然后 MDM 侧 mwr -force R_CTRL=1 手动起 job, 再观察计数器/done —— 区分 MB DP 写通路 vs 引擎侧
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "ENG: --- 现状 (fw 已起 job, 等待中) ---"
puts "ENG: R_CTRL(0x00) = [mrd -force 0x44A00000]"
puts "ENG: cyc_mac(0x4C) = [mrd -force 0x44A0004C]"
puts "ENG: cyc_tot(0x50) = [mrd -force 0x44A00050]"
puts "ENG: IN1(0x30) = [mrd -force 0x44A00030]"
puts "ENG: WB(0x34)  = [mrd -force 0x44A00034]"
puts "ENG: OUT(0x38) = [mrd -force 0x44A00038]"
after 1000
puts "ENG: --- 1s 后再读 (看计数器是否在变) ---"
puts "ENG: cyc_mac(0x4C) = [mrd -force 0x44A0004C]"
puts "ENG: cyc_tot(0x50) = [mrd -force 0x44A00050]"
puts "ENG: R_CTRL(0x00) = [mrd -force 0x44A00000]"
puts "ENG: --- MDM 手动起 job: mwr -force 0x44A00000 0x1 ---"
mwr -force 0x44A00000 0x1
after 500
puts "ENG: +500ms: R_CTRL = [mrd -force 0x44A00000]  cyc_mac = [mrd -force 0x44A0004C]  cyc_tot = [mrd -force 0x44A00050]"
after 2000
puts "ENG: +2.5s:  R_CTRL = [mrd -force 0x44A00000]  cyc_mac = [mrd -force 0x44A0004C]  cyc_tot = [mrd -force 0x44A00050]"
after 5000
puts "ENG: +7.5s:  R_CTRL = [mrd -force 0x44A00000]  cyc_mac = [mrd -force 0x44A0004C]  cyc_tot = [mrd -force 0x44A00050]"
puts "ENG: SCRATCH04 = [mrd -force 0x8C300000 5]"
con
after 500
puts "ENG: done, MB 已放行 (con)"
exit
