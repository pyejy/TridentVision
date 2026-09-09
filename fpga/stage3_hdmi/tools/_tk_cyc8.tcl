# _tk_cyc8.tcl — P3c：TK_CYC(0x44A3001C)/SN_CYC 8 帧稳态采样（cyc_q 在 start 清零、done 持末值，
#   采样间隔 1.3s ≳ 2 帧周期，命中不同帧相位取众数档）
connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB_TARGET"; disconnect; exit }
for {set k 0} {$k < 8} {incr k} {
  puts "s$k: tkcyc=[mrd -force 0x44A3001C 1] tkctrl=[mrd -force 0x44A30000 1] sncyc=[mrd -force 0x44A2801C 1]"
  after 1300
}
disconnect
exit
