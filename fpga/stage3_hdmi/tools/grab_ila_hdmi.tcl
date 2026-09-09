# grab_ila_hdmi.tcl — 线 2 显示链路 ILA 抓取（bit 已烧、固件已跑，直接附加）
# 用法：cmd /c 'D:\Xilinx\Vivado\2024.1\bin\vivado.bat -mode batch -source grab_ila_hdmi.tcl'
#   （需 hw_server 已起；run_xsct 环境或 vivado -mode tcl 均可）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set LTX  [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.ltx"]
set OUT  [file join $ROOT "tools" "ila_capture"]
file mkdir $OUT

open_hw_manager
connect_hw_server -url localhost:3121
open_hw_target
set dev [lindex [get_hw_devices xc7k325t*] 0]
current_hw_device $dev
if {[file exists $LTX]} { set_property PROBES.FILE $LTX $dev }
refresh_hw_device $dev
after 500

set ilas [get_hw_ilas -of $dev]
puts "ILAS: $ilas"
set ila [lindex $ilas 0]

proc dump_ila {ila path} {
    set d [upload_hw_ila_data $ila]
    current_hw_ila_data $d
    write_hw_ila_data -force -csv_file $path $d
}

proc wait_trig {ila timeout_ms} {
    # 2024.1 hw_ila 无 CONTROL.TRIGGER_STATUS 属性；触发源 free-run，直接阻塞等
    wait_on_hw_ila $ila
    return 1
}

# ---- 抓 1：帧起点（next_frame_sync 上升沿），前 1024 后 7168 拍 ----
set_property CONTROL.DATA_DEPTH 8192 $ila
set_property CONTROL.TRIGGER_POSITION 1024 $ila
set tr [lindex [get_hw_probes -of $ila -filter {NAME =~ "*next_frame_sync*"}] 0]
puts "TRIG_PROBE: $tr"
set_property TRIGGER_COMPARE_VALUE eq1'b1 $tr
run_hw_ila $ila
puts "ILA_ARMED: frame start"

if {[wait_trig $ila 10000]} {
    dump_ila $ila [file join $OUT "frame_start.csv"]
    puts "CAPTURED: frame_start.csv"
} else {
    puts "TIMEOUT: frame start 未触发（仍尝试 upload）"
    if {![catch {dump_ila $ila [file join $OUT "frame_start_timeout.csv"]} msg]} {
        puts "CAPTURED: frame_start_timeout.csv（未触发数据，仅供参考）"
    }
}

# ---- 抓 2：行请求（next_line_req_sync=1），看行边界微观 ----
set_property CONTROL.TRIGGER_POSITION 2048 $ila
# 解除抓 1 的触发条件（多 probe 触发是 AND 关系）
set_property TRIGGER_COMPARE_VALUE eq1'bx $tr
set tr2 [lindex [get_hw_probes -of $ila -filter {NAME =~ "*next_line_req_sync*"}] 0]
set_property TRIGGER_COMPARE_VALUE eq1'b1 $tr2
run_hw_ila $ila
puts "ILA_ARMED: line req"
if {[wait_trig $ila 10000]} {
    dump_ila $ila [file join $OUT "line_req.csv"]
    puts "CAPTURED: line_req.csv"
} else {
    puts "TIMEOUT: line req 未触发（仍尝试 upload）"
    if {![catch {dump_ila $ila [file join $OUT "line_req_timeout.csv"]} msg]} {
        puts "CAPTURED: line_req_timeout.csv（未触发数据，仅供参考）"
    }
}

# ---- 抓 3：帧末供应窗（line_cnt==478 且 rd_start==1），覆盖 y=479 全行 ----
set_property CONTROL.TRIGGER_POSITION 512 $ila
# 解除抓 2 的触发条件
set_property TRIGGER_COMPARE_VALUE eq1'bx $tr2
set tr_lc [lindex [get_hw_probes -of $ila -filter {NAME =~ "*line_cnt*"}] 0]
set tr_rs [lindex [get_hw_probes -of $ila -filter {NAME =~ "*rd_start*"}] 0]
set_property TRIGGER_COMPARE_VALUE eq9'h1de $tr_lc
set_property TRIGGER_COMPARE_VALUE eq1'b1 $tr_rs
run_hw_ila $ila
puts "ILA_ARMED: frame end (line478 rd_start)"
if {[wait_trig $ila 30000]} {
    dump_ila $ila [file join $OUT "frame_end.csv"]
    puts "CAPTURED: frame_end.csv"
} else {
    puts "TIMEOUT: frame end 未触发（仍尝试 upload）"
    if {![catch {dump_ila $ila [file join $OUT "frame_end_timeout.csv"]} msg]} {
        puts "CAPTURED: frame_end_timeout.csv（未触发数据，仅供参考）"
    }
}

close_hw_target
disconnect_hw_server
close_hw_manager
puts "ILA_GRAB_DONE"
