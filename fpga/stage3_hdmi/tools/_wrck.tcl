# _wrck.tcl — AXI-Lite 写通道活性: MDM 写 CFG0/HW 再读回
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "WR: 现状 CFG0 = [mrd -force 0x44A00004 1]"
puts "WR: MDM 写 CFG0=0x00000007..."
mwr -force 0x44A00004 0x00000007
puts "WR: 回读 CFG0 = [mrd -force 0x44A00004 1]"
puts "WR: MDM 写 HW=0x11223344..."
mwr -force 0x44A00008 0x11223344
puts "WR: 回读 HW = [mrd -force 0x44A00008 1]"
puts "WR: MDM 写 DDR 0x8C300020=0xCAFE0001..."
mwr -force 0x8C300020 0xCAFE0001
puts "WR: 回读 DDR = [mrd -force 0x8C300020 1]"
puts "WR: 恢复 CFG0=0x01230000 HW=0x00600060"
mwr -force 0x44A00004 0x01230000
mwr -force 0x44A00008 0x00600060
con
after 200
exit
