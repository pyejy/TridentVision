# p6_bank_probe2.tcl — 逐行 puts 避免 mrd 换行截断
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
foreach {bn base} {0 0x8C000000 1 0x8C100000 2 0x8C200000} {
    puts "P6B: bank$bn y10_x638x639 [format 0x%X [expr $base + 14076]] = [mrd -force [format 0x%X [expr $base + 14076]] 1]"
    puts "P6B: bank$bn y10_x0x1     [format 0x%X [expr $base + 12800]] = [mrd -force [format 0x%X [expr $base + 12800]] 1]"
    puts "P6B: bank$bn y0_x638x639  [format 0x%X [expr $base + 1276]]  = [mrd -force [format 0x%X [expr $base + 1276]] 1]"
    puts "P6B: bank$bn y100_x638x639 [format 0x%X [expr $base + 129276]] = [mrd -force [format 0x%X [expr $base + 129276]] 1]"
}
puts "P6B: DONE"
exit
