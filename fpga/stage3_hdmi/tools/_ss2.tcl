# _ss2.tcl — 干净机断点单步 jid58 boot 装载环（重烧净化引擎 + 原位上下文）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set INBIN [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
set ROMBIN [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp.bin"]]
connect
catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
catch {stop}
catch {bpremove all}
after 200
catch {targets -set -filter {name =~ "*xc7k325t*"}}
if {[catch {fpga -f $BIT} emsg]} { puts "SS2: fpga 失败 $emsg"; exit 1 }
set t0 [clock seconds]
puts "SS2: fpga 完成，等 TF done..."
after 1500
catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
catch {stop}
set dn 0
for {set j 0} {$j < 90} {incr j} {
    if {![catch {mrd -force 0x44A00090 1} ts]} {
        scan [lindex $ts 1] "%x" v
        set dn [expr {($v>>31)&1}]
        if {$dn == 1} break
    }
    after 2000
}
puts "SS2: TF done=$dn 耗时=[expr {[clock seconds]-$t0}]s"
if {$dn != 1} { puts "SS2: loader 未 done"; exit 1 }
# blob 首检（幸存则跳过补灌）
set hdr [lindex [mrd -force 0x8A015360 1] 1]
puts "SS2: blob hdr = $hdr"
if {![string match -nocase "*00090000" $hdr]} {
    puts "SS2: blob 受损，补灌 56380 字..."
    mwr -force -bin -file $ROMBIN 0x8A000000 56380
    puts "SS2: 补灌后 hdr = [lindex [mrd -force 0x8A015360 1] 1]"
}
# 输入区首检（0x80000000 首字非空即可，否则重灌）
set in0 [lindex [mrd -force 0x80000000 1] 1]
puts "SS2: input 首字 = $in0"
# 全新干净 dow
mwr -force 0x8C300078 0x0
mwr -force 0x8C300084 0x0
mwr -force 0x8C30001C 0x0
puts "SS2: dow tv3h_fw.elf（零 rst）..."
dow $ELF
puts "SS2: PC0 = [rrd pc]"
con
# 盯 SCRATCH[4] 到 57（job58 即将装载）
set seen 0
for {set i 0} {$i < 300} {incr i} {
    after 200
    catch {stop}
    after 60
    set s4 [lindex [mrd -force 0x8C300010 1] 1]
    scan $s4 "%x" v4
    if {$v4 >= 57} { set seen 1; break }
    con
    after 60
}
puts "SS2: SCRATCH[4]=$s4 seen57=$seen i=$i"
if {!$seen} { puts "SS2: 未到 57，放弃"; con; exit 1 }
# 已在 job57 窗口：设断点放行至 jid58 装载环入口
bpadd 0x6d64
con
set hit 0
for {set i 0} {$i < 40} {incr i} {
    after 250
    set s [catch {state} msg]; set st $msg
    if {[string match -nocase "*stop*" $st]} { set hit 1; break }
}
puts "SS2: bp hit=$hit state=$st PC=[rrd pc]"
if {!$hit} { puts "SS2: 断点未命中"; bpremove all; con; exit 1 }
# 单步 56 拍，抓 hdr/指针/字面量
for {set i 0} {$i < 56} {incr i} {
    set pc  [lindex [rrd pc] 1]
    set r3  [lindex [rrd r3] 1]
    set r4  [lindex [rrd r4] 1]
    set r5  [lindex [rrd r5] 1]
    set r11 [lindex [rrd r11] 1]
    puts "SS2: i=$i pc=$pc r3=$r3 r4=$r4 r5=$r5 r11=$r11"
    catch {stp}
    after 15
}
puts "SS2: 步完 PC=[rrd pc]"
for {set k 0} {$k < 9} {incr k} {
    set a [format "0x%08X" [expr 0x44A0005C + 4*$k]]
    puts "SS2: ATTN[$k] = [lindex [mrd -force $a 1] 1]"
}
puts "SS2: blob[1..3] MDM = [lindex [mrd -force 0x8A015364 1] 1] [lindex [mrd -force 0x8A015368 1] 1] [lindex [mrd -force 0x8A01536C 1] 1]"
bpremove all
con
after 200
exit
