# inject_score.tcl — 注入固定输入并同会话取"注入帧"的 g_dets（确定性停核版）
# 多帧版：env INJ_FID（默认 2）→ 注入 live_input<fid>.bin，产物 inj_act<fid>.bin / inj_gzall<fid>.bin / inj_gdets<fid>.bin
#
# 确定性修复（fid=4 全灭破案）：
#   旧版两处竞态——(1) 等 postprocess 轮询 1000ms，stop 落点可能滑进 jobs 期，此时 crop_active=1，
#     注入帧被分块 crop 覆写（job0 后启动，main.c:409/366）；(2) 等注入帧 postprocess 轮询 2000ms
#     过粗，stop 落点滑出 postprocess 窗口进入下一周期 jobs，激活区被逐 job 覆写为实况帧 → 混合态。
#   新版：所有停核落点必须验证 SCRATCH[4]∈[250,258]（postprocess 子阶段，main.c:178/206/215/224），
#   不在窗口内立即 con 放行重等；捕获失败则重新注入，外层 retry 最多 6 轮。轮询 50ms（破帧长共振）。
# 流程：停准 postprocess → 覆写输入区 → con 等注入帧 postprocess 停准 → dump act/gzall
#       → con 等 pp_finish（stage=259，Phase 1c-B）→ 停核 dump g_dets（=注入帧解码）
set FID 2
if {[info exists ::env(INJ_FID)]} { set FID $::env(INJ_FID) }
set OUT  [file normalize [file join [file dirname [info script]] ".." "dumps"]]
set INJ  [file join $OUT "live_input${FID}.bin"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}

proc scratch4 {} { set s [mrd -force 0x8C300010 1]; scan [lindex $s 1] %x v; return $v }
proc infer {}    { set s [mrd -force 0x8C300000 1]; scan [lindex $s 1] %x v; return $v }

# 等 postprocess 窗口（stage>=250）并停准在窗口内（250..258），否则放行重等
proc wait_post_stop {tag} {
    set t0 [clock seconds]
    while {1} {
        # P0-E 修复：260-262（jobs 窗口内 finish 步）/259（finish 完成持留）也是 >=250，
        # 若只按 >=250 判定会在 finish 步期间 stop（crop 活跃，注入竞态）→ 必须只认 [250,258]
        while {1} { set s4 [scratch4]; if {$s4 >= 250 && $s4 <= 258} break
            after 5
            if {[clock seconds] - $t0 > 120} { puts "INJS: $tag 等 postprocess 超时"; exit 1 }
        }
        stop
        after 200
        set s [scratch4]
        if {$s >= 250 && $s <= 258} { return $s }
        puts "INJS: $tag 停核落点 stage=$s 滑出窗口，放行重等"
        con
        after 300
        if {[clock seconds] - $t0 > 120} { puts "INJS: $tag 停准超时"; exit 1 }
    }
}

# 外层 retry：捕获注入帧 postprocess 失败（落点滑出）时重新注入
set done 0
for {set try 1} {$try <= 6 && !$done} {incr try} {
    # 1) 停准 postprocess（此时 crop 必已静止：crop 在 jobs 期分块完成，postprocess 期输入区自由）
    set s0 [wait_post_stop "轮$try 注入点"]
    set N0 [infer]
    puts "INJS: 轮$try 停准 @postprocess stage=$s0, infer=N0=$N0"

    # 2) 注入固定输入
    puts "INJS: 覆写输入区（live_input$FID.bin, 73728 字）..."
    mwr -force -bin -file $INJ 0x80000000 73728
    puts "INJS: 回验头2字 = [mrd -force 0x80000000 2]"

    # 3) con，等注入帧 postprocess（严格 infer==N0+1 且 stage∈[250,258]），停准验证
    #    P3b 修复：snapshot 窗口由 ~55ms（fw 软件版）缩至 ~25ms（PL 并行版），50ms 轮询会漏过
    #    注入帧窗口、错捕后续实时帧（fid=3 实测漏至 N0+3 → dump 实时帧激活全挂）——
    #    故判定收紧为 ==N0+1，漏帧（>N0+1）即放行重新注入；轮询加密 50→40ms。
    con
    puts "INJS: 已 con，等注入帧周期..."
    set t1 [clock seconds]
    set missed 0
    while {1} {
        after 5
        set ni [infer]; set st [scratch4]
        if {$ni == $N0 + 1 && $st >= 250 && $st <= 258} break
        if {$ni > $N0 + 1} { set missed 1; break }
        if {[clock seconds] - $t1 > 120} { puts "INJS: 轮$try 等注入周期超时 ni=$ni st=$st"; exit 1 }
    }
    if {$missed} {
        puts "INJS: 轮$try 注入帧窗口漏过（infer=$ni 已 >N0+1），放行重新注入"
        after 300
        continue
    }
    stop
    after 200
    set s1 [scratch4]
    set N1 [infer]
    if {$s1 < 250 || $s1 > 258} {
        puts "INJS: 轮$try 捕获落点 stage=$s1 滑出窗口（infer=$N1），放行重新注入"
        con
        after 300
        continue
    }
    puts "INJS: 轮$try 捕获成功 @infer=$N1 stage=$s1"

    # 4) dump 注入帧全激活 + gzall（停核态，mrd 期间 fw 不动，安全）
    puts "INJS: dump inj_act$FID（3.5MB）..."
    mrd -bin -file [file join $OUT "inj_act${FID}.bin"] 0x82000000 886000
    puts "INJS: dump inj_gzall$FID..."
    mrd -bin -file [file join $OUT "inj_gzall${FID}.bin"] 0x88020F40 15120
    set done 1
}
if {!$done} { puts "INJS: 6 轮均未停准，放弃"; exit 1 }

# 5) fw 握手捕获 gdets：SCRATCH[62]=0x6D17 为捕获请求；fw 于下一帧 postprocess 入口
#    （finish 保险已收尾、g_dets=本帧解码终值）自旋并 ack SCRATCH[63]——
#    轮询抓窗（~15-23ms）五连漏后改此契约，零竞态零漏帧。dump 完清标志 con，fw 续跑。
puts "INJS: 置 gdets 捕获请求 SCRATCH[62]=0x6D17（stop 态预置）..."
mwr -force 0x8C3000F8 0x6D17
con
set t2 [clock seconds]
while {1} {
    after 100
    set ack [mrd -force 0x8C3000FC 1]
    scan [lindex $ack 1] %x av
    if {$av == 0x6D17} break
    if {[clock seconds] - $t2 > 120} { puts "INJS: 等 gdets ack 超时 ack=$ack"; mwr -force 0x8C3000F8 0; exit 1 }
}
set n2 [infer]
puts "INJS: gdets 捕获（fw 自旋 ack @infer=$n2），stop dump..."
stop
after 200
puts "INJS: dump inj_gdets$FID..."
mrd -bin -file [file join $OUT "inj_gdets${FID}.bin"] 0x88000000 1801
mwr -force 0x8C3000F8 0
puts "INJS: 完成（inj_gdets${FID}.bin = 注入帧的解码结果，fw 握手捕获 @infer=$n2）"
exit
