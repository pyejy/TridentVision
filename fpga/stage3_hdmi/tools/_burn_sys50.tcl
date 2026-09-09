# _burn_sys50.tcl — 烧 sys50（主域 50M 回退版 impl_1）+ 放行即停 + 等 done + DDR 幸存核查 + dow M4D
# 流程同 _burn_rr2.tcl（零垃圾窗口流），新增：done 后 DDR 幸存核查（§32.3.4 新纪律：
#   每次重烧后读首字验证，不盲信幸存也不盲信衰变；rom_bmp 不对则需 _prefill_rombmp.tcl 补灌）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
connect
catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
catch {stop}
after 200
mwr -force 0x44A00044 0x2
puts "BURN50: cam_pwr OFF"
catch {targets -set -filter {name =~ "*xc7k325t*"}}
if {[catch {fpga -f $BIT} emsg]} { puts "BURN50: fpga 失败 $emsg"; exit 1 }
set t_burn [clock seconds]
puts "BURN50: fpga 完成 t_burn=$t_burn"
after 1500
# ---- 等放行（stop 成功=放行），放行即停住 ----
set ok 0
for {set i 0} {$i < 60} {incr i} {
    after 2000
    if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}} m0] && ![catch {stop} m1]} {
        set ok 1
        break
    }
}
set t_rel [clock seconds]
puts "BURN50: 放行 ok=$ok 约 [expr {($i+1)*2}]s"
if {!$ok} { puts "BURN50: 120s 未放行"; exit 1 }
# ---- MB 保持 stopped，盯 TF_STAT 到 done 或 FAIL_HOLD(state9 且 retry>=3) ----
set dn 0; set er 0; set ec 0; set st 0; set rt 0; set ps 0
for {set j 0} {$j < 120} {incr j} {
    if {![catch {mrd -force 0x44A00090 1} ts]} {
        scan [lindex $ts 1] "%x" v
        set dn [expr {($v>>31)&1}]; set er [expr {($v>>30)&1}]
        set ec [expr {($v>>26)&15}]; set st [expr {($v>>22)&15}]
        set rt [expr {($v>>18)&15}]; set ps [expr {$v&0x3FFFF}]
        if {$dn == 1} break
        if {$st == 9 && $rt >= 3} break
    }
    after 2000
}
set t_done [clock seconds]
puts [format "BURN50: TF_STAT终态 done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d wait=%ds load_sec全=%d" $dn $er $ec $st $rt $ps [expr {$t_done-$t_rel}] [expr {$t_done-$t_burn}]]
if {$dn != 1} { puts "BURN50: loader 未 done，fw 不部署"; exit 1 }
# ---- DDR 幸存核查（§32.3.4 纪律）----
puts "BURN50: WT@0x80080000   = [mrd -force 0x80080000 1]（exp 00295325）"
puts "BURN50: ROM3@0x8A040000 = [mrd -force 0x8A040000 1]（exp 0000008B）"
puts "BURN50: ROMBMP@0x8A000000 = [mrd -force 0x8A000000 1]（loader 不灌此区；00400000=幸存，否则需 _prefill_rombmp.tcl）"
# ---- dow M4D（MB 全程 stopped，零垃圾窗口） ----
puts "BURN50: dow M4D..."
dow $ELFM4D
puts "BURN50: con"
con
after 4000
catch {stop}
puts "BURN50: SCRATCH08(4s) = [mrd -force 0x8C300000 8]"
puts "BURN50: RCTRL = [mrd -force 0x44A00000 1]"
con
puts "BURN50: done"
exit
