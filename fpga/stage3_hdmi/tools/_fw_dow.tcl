connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB_TARGET"; disconnect; exit }
rst -processor
after 800
dow C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3_hdmi/fw/build/tv3h_fw.elf
puts "DOW_DONE"
con
after 500
puts "FW_RUNNING"
disconnect
exit
