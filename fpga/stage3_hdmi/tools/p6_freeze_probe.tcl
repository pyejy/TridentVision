# p6_freeze_probe.tcl — 相机断电定格后读 bank stamp（无覆写竞争）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x44A00044 1
puts "P6F: 相机已断电，定格 5s..."
after 5000
foreach {bn base} {0 0x8C000000 1 0x8C100000 2 0x8C200000} {
    puts "P6F: bank$bn y10_x0x1 = [mrd -force [format 0x%X [expr $base + 12800]] 1]"
    puts "P6F: bank$bn y10_x638x639 = [mrd -force [format 0x%X [expr $base + 14076]] 1]"
    puts "P6F: bank$bn y0_x0x1 = [mrd -force [format 0x%X [expr $base + 0]] 1]"
    puts "P6F: bank$bn y479_x0x1 = [mrd -force [format 0x%X [expr $base + 479*1280]] 1]"
}
mwr -force 0x44A00044 3
puts "P6F: 相机已复电（reg=3）"
puts "P6F: DONE"
exit
