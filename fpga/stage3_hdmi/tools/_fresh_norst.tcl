# _fresh_norst.tcl — fpga -f + 等 TF done, 全程零 rst, dow stub3 验证写通路
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set STUB  [file join $ROOT "tools" "_stub3.elf"]
connect
catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
catch {stop}
after 200
catch {targets -set -filter {name =~ "*xc7k325t*"}}
if {[catch {fpga -f $BIT} emsg]} { puts "FN: fpga 失败 $emsg"; exit 1 }
set t_burn [clock seconds]
puts "FN: fpga 完成"
after 1500
set ok 0
for {set i 0} {$i < 60} {incr i} {
    after 2000
    if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}} m0] && ![catch {stop} m1]} {
        set ok 1
        break
    }
}
puts "FN: 放行 ok=$ok"
if {!$ok} { puts "FN: 未放行"; exit 1 }
set dn 0; set ps 0
for {set j 0} {$j < 120} {incr j} {
    if {![catch {mrd -force 0x44A00090 1} ts]} {
        scan [lindex $ts 1] "%x" v
        set dn [expr {($v>>31)&1}]; set er [expr {($v>>30)&1}]
        set st [expr {($v>>22)&15}]; set rt [expr {($v>>18)&15}]; set ps [expr {$v&0x3FFFF}]
        if {$dn == 1} break
        if {$st == 9 && $rt >= 3} break
    }
    after 2000
}
puts "FN: TF_STAT done=$dn err=$er retry=$rt prog_sec=$ps load_sec=[expr {[clock seconds]-$t_burn}]"
if {$dn != 1} { puts "FN: loader 未 done"; exit 1 }
# ---- 零 rst: MB 保持放行时 stop 状态, 直接 dow stub3 ----
puts "FN: WT 抽点 = [mrd -force 0x80080000 1]（exp 00295325）"
mwr -force 0x44A00004 0x0
mwr -force 0x44A00008 0x0
mwr -force 0x44A0000C 0x0
mwr -force 0x00007800 0x0
dow $STUB
puts "FN: stub PC0 = [rrd pc]"
con
after 400
catch {stop}
after 200
puts "FN: stub PC = [rrd pc]"
puts "FN: CFG0(DLMB读0x7000)   = [mrd -force 0x44A00004 1]（exp E8807800 类）"
puts "FN: HW(AXI-DDR读blob)    = [mrd -force 0x44A00008 1]（exp 00090000）"
puts "FN: HWO(DLMB写后读0x7800)= [mrd -force 0x44A0000C 1]（exp 12345678）"
puts "FN: LMB 0x7800(MDM视角)  = [mrd -force 0x00007800 1]"
con
after 200
exit
