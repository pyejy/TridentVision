# _pcburst.tcl — PC 12 连拍定位 fw 精确位置 + pp/display 状态变量
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
for {set i 1} {$i <= 12} {incr i} {
    catch {stop}
    after 60
    puts "PCB$i [catch {rrd pc} p] $p"
    con
    after 90
}
catch {stop}
after 100
puts "PCB s_pp_pending(0xC630): [mrd -force 0x0000C630 1]"
puts "PCB SCR0/1/2/3: [mrd -force 0x8C300000 4]"
puts "PCB R_CTRL: [mrd -force 0x44A00000 1]"
puts "PCB SN_CTRL(0x44A28000): [mrd -force 0x44A28000 1]"
puts "PCB dets_valid: [mrd -force 0x0000E76C 1]"
con
puts "PCB done"
exit
