# _m4d_run3.tcl — rst -system 清 MB DP 总线野事务 → dow M4D → con → 活性验证
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "M4D3: rst -system..."
catch {rst -system} s
puts "M4D3: rst -system -> $s"
after 1000
catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
catch {stop}
after 300
puts "M4D3: dow..."
dow $ELFM4D
puts "M4D3: con"
con
after 4000
catch {stop}
puts "M4D3: SCRATCH04(4s) = [mrd -force 0x8C300000 5]"
puts "M4D3: RCTRL = [mrd -force 0x44A00000 1]"
con
puts "M4D3: 若 SCRATCH 已滚动则 fw 活性恢复，等 60s 后另行 dump"
exit
