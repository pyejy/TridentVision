connect
after 1500
set ok 0
for {set i 0} {$i < 10} {incr i} {
  if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}}]} { set ok 1; break }
  after 2000
}
if {!$ok} { puts "NO_MB_TARGET"; disconnect; exit }
puts "wr_gz:  [mwr -force 0x44A28004 0x88020F40]"
puts "wr_amax:[mwr -force 0x44A28008 0x00000000]"
puts "rd_gz:  [mrd -force 0x44A28004 1]"
puts "wr_start:[mwr -force 0x44A28000 0x1]"
after 300
puts "ctrl+300ms: [mrd -force 0x44A28000 1]"
puts "cyc+300ms:  [mrd -force 0x44A2801C 1]"
after 2000
puts "ctrl+2.3s:  [mrd -force 0x44A28000 1]"
puts "cyc+2.3s:   [mrd -force 0x44A2801C 1]"
puts "gz_ddr:     [mrd -force 0x88020F40 4]"
disconnect
exit
