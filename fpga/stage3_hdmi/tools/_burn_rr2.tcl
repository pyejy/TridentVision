# _burn_rr2.tcl — 重烧 impl_rr1 + 放行即停 + 等 done + dow M4D（垃圾-MB 窗口归零流）
# 流程：fpga -f → 轮询放行（err 或 done 都会经 tf_ok 放 MB）→ 立即 stop 保持（MB 不跑垃圾，
#   loader 独享 AXI）→ 盯 TF_STAT 到 done=1（或 retry 耗尽 FAIL_HOLD）→ dow M4D elf → con
#   → 4s 活性验证（SCRATCH 应滚动）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_rr1" "stage3_hdmi_top.bit"]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
connect
catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
catch {stop}
after 200
mwr -force 0x44A00044 0x2
puts "BURN2: cam_pwr OFF"
catch {targets -set -filter {name =~ "*xc7k325t*"}}
if {[catch {fpga -f $BIT} emsg]} { puts "BURN2: fpga 失败 $emsg"; exit 1 }
set t_burn [clock seconds]
puts "BURN2: fpga 完成 t_burn=$t_burn"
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
puts "BURN2: 放行 ok=$ok 约 [expr {($i+1)*2}]s load_sec粗=[expr {$t_rel-$t_burn}]"
if {!$ok} { puts "BURN2: 120s 未放行"; exit 1 }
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
puts [format "BURN2: TF_STAT终态 done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d wait=%ds load_sec全=%d" $dn $er $ec $st $rt $ps [expr {$t_done-$t_rel}] [expr {$t_done-$t_burn}]]
if {$dn != 1} { puts "BURN2: loader 未 done，fw 不部署"; exit 1 }
# ---- dow M4D（MB 全程 stopped，零垃圾窗口） ----
puts "BURN2: dow M4D..."
dow $ELFM4D
puts "BURN2: con"
con
after 4000
catch {stop}
puts "BURN2: SCRATCH08(4s) = [mrd -force 0x8C300000 8]"
puts "BURN2: RCTRL = [mrd -force 0x44A00000 1]"
con
puts "BURN2: done"
exit
