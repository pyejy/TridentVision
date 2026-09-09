# ============================================================================
# resume_impl_ip3b.tcl — IP3B：placed dcp + 修正 XDC 叠加 → route → 门禁写 bit
# 背景：IP3 全量重建（PRF-FSM 修复后）bit 已出但 WNS=-2.076/TNS=-9.32/22EP，
#       根因=P3 重构把同步器移入 u_ip_core/ 层次，stage3_hdmi_pin.xdc 的 CDC 豁免
#       用扁平单元名全部失配（build_ip3r.log 实证 12-180 警告 31 条，恰覆盖
#       xdc:52-61/115-116 八条）。本续跑用层次健壮化后的 xdc 叠加，直接重布线。
# 用法：_resume_ip3b.bat（powershell Start-Process 分离启动）
# 标志：ACCEL_IP3B_START / ACCEL_IP3B_XDC_OK / ACCEL_IP3B_MATCH_* / ROUTE_DONE /
#       ACCEL_IP3B_WNS= / ACCEL_IP3B_WHS= / ACCEL_IP3B_BIT_OK |
#       ACCEL_IP3B_TIMING_FAIL | ACCEL_IP3B_OOM | ACCEL_IP3B_ERROR / ACCEL_IP3B_DONE
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
cd [file dirname $script_dir]
# 至此 cwd = stage3_hdmi/；reports/ 已存在

puts "ACCEL_IP3B_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"

# ---- 1) 打开 placed 检查点（本轮重建产物，含 PRF-FSM 新网单；约束已内嵌旧版） ----
set dcp ./vivado/tv3h.runs/impl_1/stage3_hdmi_top_placed.dcp
if {[catch {open_checkpoint $dcp} msg]} {
    puts "ACCEL_IP3B_ERROR open_checkpoint: $msg"
    exit 2
}
puts "ACCEL_IP3B_STATUS: checkpoint opened: $dcp"

# ---- 2) 叠加修正后 XDC（扁平名→-hier -filter；时钟名条款 47/48/86/97 原样） ----
# dcp 内嵌旧约束中失配的 get_cells 条款无副作用（空匹配），新条款叠加后
# CDC 豁免恢复生效；create_clock/set_property 重复施加为幂等覆盖。
if {[catch {read_xdc ./constraints/stage3_hdmi_pin.xdc} msg]} {
    puts "ACCEL_IP3B_ERROR read_xdc: $msg"
    exit 3
}
puts "ACCEL_IP3B_XDC_OK"

# ---- 2b) 匹配计数自检：8 条改修约束必须非零，u_axil 条款复查 ----
foreach {tag pat} {
    nlr_d1   {NAME =~ */nlr_d1_reg}
    nfr_d1   {NAME =~ */nfr_d1_reg}
    nlr_dN   {NAME =~ */nlr_d?_reg}
    nfr_dN   {NAME =~ */nfr_d?_reg}
    ffpx_d1  {NAME =~ */ffpx_d1_reg}
    ffpx_dN  {NAME =~ */ffpx_d?_reg}
    cbnk_d1  {NAME =~ */cbnk_d1_reg[*]}
    cbnk_dN  {NAME =~ */cbnk_d?_reg[*]}
    axil_lost {NAME =~ *u_axil/lost_s1_reg[*]}
    axil_cfg {NAME =~ *u_axil/cfg_*}
} {
    puts "ACCEL_IP3B_MATCH_$tag=[llength [get_cells -hier -filter $pat]]"
}

# ---- 3) 跳过 phys_opt_design（内存纪律），直接布线 ----
if {[catch {route_design} msg]} {
    if {[string match -nocase "*memory*" $msg] || [string match -nocase "*alloc*" $msg]} {
        puts "ACCEL_IP3B_OOM route_design: $msg"
    } else {
        puts "ACCEL_IP3B_ERROR route_design: $msg"
    }
    exit 4
}
puts "ACCEL_IP3B_ROUTE_DONE"

# ---- 4) 报告 + routed 检查点 ----
report_timing_summary -file reports/ip3b_timing_resume.rpt
report_utilization   -file reports/ip3b_util_resume.rpt
if {[catch {write_checkpoint -force ./vivado/tv3h.runs/impl_1/stage3_hdmi_top_routed_ip3b.dcp} msg]} {
    puts "ACCEL_IP3B_ERROR write_checkpoint: $msg"
    exit 5
}
puts "ACCEL_IP3B_STATUS: routed dcp written"

# ---- 5) WNS / WHS ----
set wns [get_property SLACK [lindex [get_timing_paths -max_paths 1 -nworst 1 -delay_type max] 0]]
set whs [get_property SLACK [lindex [get_timing_paths -max_paths 1 -nworst 1 -delay_type min] 0]]
puts "ACCEL_IP3B_WNS=$wns"
puts "ACCEL_IP3B_WHS=$whs"

# ---- 6) 时序门禁：双非负才覆盖写位流，否则只落 failing 端点报告 ----
if {$wns >= 0 && $whs >= 0} {
    if {[catch {write_bitstream -force ./vivado/tv3h.runs/impl_1/stage3_hdmi_top.bit} msg]} {
        puts "ACCEL_IP3B_ERROR write_bitstream: $msg"
        exit 6
    }
    puts "ACCEL_IP3B_BIT_OK ./vivado/tv3h.runs/impl_1/stage3_hdmi_top.bit"
} else {
    puts "ACCEL_IP3B_TIMING_FAIL"
    # failing 端点前 20 条（setup / hold 谁失败出谁）。
    # 关注项：u_pixel_fifo→line_buf（-0.042 异步 FIFO 读侧）与
    # u_license/eng_rstn_allow→u_mac CE（-0.061 准静态门控）是否随豁免恢复消失；
    # 若仍在，如实记录，不现场加约束、不改 RTL。
    if {$wns < 0} {
        report_timing -max_paths 20 -delay_type max -slack_lesser_than 0 \
            -file reports/ip3b_failing_setup.rpt
        puts "ACCEL_IP3B_STATUS: failing setup paths -> reports/ip3b_failing_setup.rpt"
    }
    if {$whs < 0} {
        report_timing -max_paths 20 -delay_type min -slack_lesser_than 0 \
            -file reports/ip3b_failing_hold.rpt
        puts "ACCEL_IP3B_STATUS: failing hold paths -> reports/ip3b_failing_hold.rpt"
    }
    puts "ACCEL_IP3B_DONE"
    exit 7
}

puts "ACCEL_IP3B_DONE"
exit 0
