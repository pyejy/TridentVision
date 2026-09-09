# _ss_jid58.tcl — 打 jobs 0..57 rom_n=0 补丁，断点单步 jid58 boot 装载环（终极取证）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
# 补丁：jobs 0..57 rom_base/rom_n 整字清 0（条目 0xA310+i*60+56）
for {set i 0} {$i < 58} {incr i} {
    mwr -force [format "0x%08X" [expr 0xA310 + $i*60 + 56]] 0x0
}
puts "SS: 补丁完成。jid0 rom字 = [mrd -force 0x0000A348 1]（exp 0）jid58 rom_off = [mrd -force 0x0000B0DC 1]（exp 000054D8）"
puts "SS: dow fw..."
dow $ELF
# 注意：dow 会重写 LMB——补丁必须在 dow 之后！重新打：
for {set i 0} {$i < 58} {incr i} {
    mwr -force [format "0x%08X" [expr 0xA310 + $i*60 + 56]] 0x0
}
puts "SS: dow 后补丁重打完成。jid0 rom字 = [mrd -force 0x0000A348 1]（exp 0）jid58 rom字 = [mrd -force 0x0000B0E0 1]（exp 00090C00）"
bpadd 0x6d64
puts "SS: 断点 @0x6d64（hdr lwi）已设，con..."
con
set hit 0
for {set i 0} {$i < 80} {incr i} {
    after 500
    set st [catch {state} msg]; set s $msg
    if {[string match -nocase "*stop*" $s]} { set hit 1; break }
}
puts "SS: hit=$hit state=$s PC=[rrd pc]"
for {set i 0} {$i < 70} {incr i} {
    set pc  [lindex [rrd pc] 1]
    set r3  [lindex [rrd r3] 1]
    set r4  [lindex [rrd r4] 1]
    set r5  [lindex [rrd r5] 1]
    set r6  [lindex [rrd r6] 1]
    set r7  [lindex [rrd r7] 1]
    set r11 [lindex [rrd r11] 1]
    set r29 [lindex [rrd r29] 1]
    puts "SS: i=$i pc=$pc r3=$r3 r4=$r4 r5=$r5 r6=$r6 r7=$r7 r11=$r11 r29=$r29"
    catch {stp}
    after 20
}
puts "SS: 单步结束 PC=[rrd pc]"
puts "SS: ATTN[0..2] = [mrd -force 0x44A0005C 1] [mrd -force 0x44A00060 1] [mrd -force 0x44A00064 1]"
puts "SS: blob hdr MDM = [mrd -force 0x8A015360 1]"
bpremove all
con
after 200
exit
