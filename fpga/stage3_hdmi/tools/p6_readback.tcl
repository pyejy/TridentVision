connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "P6RB: SCR21(右635,100) = [mrd -force 0x8C300054 1]"
puts "P6RB: SCR22(左0,100)   = [mrd -force 0x8C300058 1]"
puts "P6RB: SCR23(右635,300) = [mrd -force 0x8C30005C 1]"
puts "P6RB: SCR1(帧计数)     = [mrd -force 0x8C300004 1]"
puts "P6RB: DONE"
exit
