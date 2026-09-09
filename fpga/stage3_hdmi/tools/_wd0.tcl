# _wd0.tcl — 隔离实验(i)：看门狗 timeout=0 禁用（stream_bad 立即清零）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "WD0: 禁用前 0x8C = [mrd -force 0x44A0008C 1]"
mwr -force 0x44A0008C 0
after 100
puts "WD0: 禁用后 0x8C = [mrd -force 0x44A0008C 1]（exp timeout=00, stream_bad=0）"
puts "WD0: DBG48   = [mrd -force 0x44A00048 1]"
exit
