# _wd3.tcl — 恢复看门狗 timeout=3（帧流在跑，fs_evt 会持续清 cur_sec）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x44A0008C 3
after 100
puts "WD3: 0x8C = [mrd -force 0x44A0008C 1]（exp timeout=03, stream_bad=0, cur_sec 跳动）"
puts "WD3: DBG48 = [mrd -force 0x44A00048 1]"
exit
