# _n5_selfstart.tcl — N=5 断电(fpga -f)自启稳定性（终态等待修复版 2026-07-29）
# 修复：原版放行后只读一次 TF_STAT，会误捕重试中间态（err=1 ecode=7，loader 自动重试中）
#   → 照 _burn_rr2.tcl 模式：放行即停保持（loader 独享 AXI）→ 盯 TF_STAT 到终态
#   （done=1 或 FAIL_HOLD state9 且 retry>=3）再判读。
# 判据：5/5 done=1 err=0 prog_sec=63408 全量；load_sec=fpga→终态 全程（实测 40s 档）
# 用法：改 BIT 指向待测 bit 后直接 xsct 跑。
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
connect
set pass 0
set fail 0
# 支持分段跑：xsct _n5_selfstart.tcl <from> <to>（缺省 1..5）
set n_from 1
set n_to   5
if {[llength $argv] >= 1} { set n_from [expr {int([lindex $argv 0])}] }
if {[llength $argv] >= 2} { set n_to   [expr {int([lindex $argv 1])}] }
for {set n $n_from} {$n <= $n_to} {incr n} {
    puts "==== N5 iter $n / 5 ===="
    catch {targets -set -filter {name =~ "*xc7k325t*"}}
    if {[catch {fpga -f $BIT} emsg]} { puts "N5($n): fpga 烧录失败 $emsg"; incr fail; continue }
    set t_burn [clock seconds]
    after 1500
    # ---- 等放行（err 或 done 都会经 tf_ok 放 MB），放行即停住保持 ----
    set ok 0
    for {set i 0} {$i < 75} {incr i} {
        after 2000
        if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}} m0] && ![catch {stop} m1]} {
            set ok 1
            break
        }
    }
    set t_rel [clock seconds]
    if {!$ok} {
        puts "N5($n): 150s 未放行（loader 未完成）"
        incr fail
        continue
    }
    # ---- MB 保持 stopped，盯 TF_STAT 到 done 或 FAIL_HOLD ----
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
    set rel_sec  [expr {$t_rel  - $t_burn}]
    set full_sec [expr {$t_done - $t_burn}]
    puts "N5($n): rel_sec=$rel_sec load_sec=$full_sec done=$dn err=$er ecode=$ec state=$st retry=$rt prog_sec=$ps"
    if {$dn == 1 && $er == 0 && $ps == 63408} { incr pass } else { incr fail }
    catch {mwr -force 0x44A00044 0x3}
    after 3000
}
puts "N5_RESULT: pass=$pass fail=$fail"
exit
