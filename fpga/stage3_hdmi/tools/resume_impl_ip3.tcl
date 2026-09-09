# ============================================================================
# resume_impl_ip3.tcl — IP3 构建断点续跑：placed dcp → route → (时序过才写) bitstream
# 背景：全量构建在 impl_1 的 phys_opt_design 阶段 OOM（16GB 主机）。phys_opt 是内存
#       黑洞且 rrC 基线不靠它也收敛过，故本续跑【跳过 phys_opt_design】直接 route。
# 用法：_resume_ip3.bat（powershell Start-Process 分离启动）
# 标志：ACCEL_RESUME_START / ACCEL_RESUME_ROUTE_DONE / ACCEL_RESUME_WNS= / WHS= /
#       ACCEL_RESUME_BIT_OK | ACCEL_RESUME_TIMING_FAIL | ACCEL_RESUME_OOM |
#       ACCEL_RESUME_ERROR / ACCEL_RESUME_DONE
# ============================================================================
set script_dir [file dirname [file normalize [info script]]]
cd [file dirname $script_dir]
# 至此 cwd = stage3_hdmi/；reports/ 已存在

puts "ACCEL_RESUME_START [clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}]"

# ---- 1) 打开 placed 检查点（独立 in-memory 设计，XDC 约束已内嵌 dcp，无需再读） ----
set dcp ./vivado/tv3h.runs/impl_1/stage3_hdmi_top_placed.dcp
if {[catch {open_checkpoint $dcp} msg]} {
    puts "ACCEL_RESUME_ERROR open_checkpoint: $msg"
    exit 2
}
puts "ACCEL_RESUME_STATUS: checkpoint opened: $dcp"

# ---- 2) 跳过 phys_opt_design，直接布线 ----
if {[catch {route_design} msg]} {
    if {[string match -nocase "*memory*" $msg] || [string match -nocase "*alloc*" $msg]} {
        puts "ACCEL_RESUME_OOM route_design: $msg"
    } else {
        puts "ACCEL_RESUME_ERROR route_design: $msg"
    }
    exit 3
}
puts "ACCEL_RESUME_ROUTE_DONE"

# ---- 3) 报告 + routed 检查点 ----
report_timing_summary -file reports/ip3_timing_resume.rpt
report_utilization   -file reports/ip3_util_resume.rpt
if {[catch {write_checkpoint -force ./vivado/tv3h.runs/impl_1/stage3_hdmi_top_routed_ip3.dcp} msg]} {
    puts "ACCEL_RESUME_ERROR write_checkpoint: $msg"
    exit 4
}
puts "ACCEL_RESUME_STATUS: routed dcp written"

# ---- 4) 从 in-memory 时序路径提取 WNS / WHS ----
set wns [get_property SLACK [lindex [get_timing_paths -max_paths 1 -nworst 1 -delay_type max] 0]]
set whs [get_property SLACK [lindex [get_timing_paths -max_paths 1 -nworst 1 -delay_type min] 0]]
puts "ACCEL_RESUME_WNS=$wns"
puts "ACCEL_RESUME_WHS=$whs"

# ---- 5) 时序门禁：双非负才写位流，否则只出 failing 端点报告 ----
if {$wns >= 0 && $whs >= 0} {
    if {[catch {write_bitstream -force ./vivado/tv3h.runs/impl_1/stage3_hdmi_top.bit} msg]} {
        puts "ACCEL_RESUME_ERROR write_bitstream: $msg"
        exit 5
    }
    puts "ACCEL_RESUME_BIT_OK ./vivado/tv3h.runs/impl_1/stage3_hdmi_top.bit"
} else {
    puts "ACCEL_RESUME_TIMING_FAIL"
    # failing 端点前 20 条（setup / hold 分开，谁失败出谁）
    # 注：若失败路径落在 u_license 的 PRF 24 轮组合逻辑/key 比较上，属预期已知项，
    #     不改 RTL——后续由多周期约束或流水线解决，此处只如实记录。
    if {$wns < 0} {
        report_timing -max_paths 20 -delay_type max -slack_lesser_than 0 \
            -file reports/ip3_failing_setup.rpt
        puts "ACCEL_RESUME_STATUS: failing setup paths -> reports/ip3_failing_setup.rpt"
    }
    if {$whs < 0} {
        report_timing -max_paths 20 -delay_type min -slack_lesser_than 0 \
            -file reports/ip3_failing_hold.rpt
        puts "ACCEL_RESUME_STATUS: failing hold paths -> reports/ip3_failing_hold.rpt"
    }
    puts "ACCEL_RESUME_DONE"
    exit 6
}

puts "ACCEL_RESUME_DONE"
exit 0
