# grab_ila_uart.tcl — Vivado hw_manager 批处理：烧带 ILA 的 bit，抓取判定四种终局
# 核分工：system_ila_0(SLOT_0=M02 uartlite AXI4LITE 全握手；SLOT_1=M01 CFG AXI4)
#         ila_0(probe0[2:0]={uart_txd, interconnect_aresetn, peripheral_aresetn})
# 抓1:标量核立即触发 → 复位/txd 电平快照
# 抓2:接口核 arm slot_0_arvalid 上升沿 → exec XSCT 发事务 → 导出
# 抓3:接口核 arm slot_0_awvalid 上升沿（写事务）→ exec XSCT → 导出
# 用法：cmd /c 'D:\Xilinx\Vivado\2024.1\bin\vivado.bat -mode batch -source grab_ila_uart.tcl'
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
set LTX  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.ltx"]
set OUT  [file join $ROOT "tools" "ila_capture"]
file mkdir $OUT

open_hw_manager
connect_hw_server -url localhost:3121
open_hw_target
set dev [lindex [get_hw_devices xc7k325t*] 0]
current_hw_device $dev
set_property PROGRAM.FILE $BIT $dev
if {[file exists $LTX]} { set_property PROBES.FILE $LTX $dev }
program_hw_devices $dev
refresh_hw_device $dev
after 1000

# ---- 区分两个 ILA 核：有 slot_0 探针的是 system_ila ----
set ila_sys ""; set ila_scalar ""
foreach i [get_hw_ilas -of $dev] {
    if {[llength [get_hw_probes -of $i -filter {NAME =~ "*slot_0*arvalid*"}]]} { set ila_sys $i } else { set ila_scalar $i }
}
puts "ILA_SYS: $ila_sys"
puts "ILA_SCALAR: $ila_scalar"
puts "ILA_SCALAR_PROBES(含xlconcat): [lsearch -all -glob -inline [get_hw_probes -of $ila_scalar] *xlconcat*]"

# 显式 upload 导出（current_hw_ila_data 可能指错核）
proc dump_ila {ila path} {
    set d [upload_hw_ila_data $ila]
    current_hw_ila_data $d
    write_hw_ila_data -force -csv_file $path $d
}

# ---- 抓 1：标量核电平快照（复位状态 + uart_txd 静态电平）----
set_property CONTROL.DATA_DEPTH 2048 $ila_scalar
set_property CONTROL.TRIGGER_POSITION 1024 $ila_scalar
run_hw_ila -trigger_now $ila_scalar
wait_on_hw_ila $ila_scalar
dump_ila $ila_scalar [file join $OUT snap_levels.csv]
puts "ILA_SNAP1: snap_levels.csv（复位+txd 电平）"

set xsct "D:\\Xilinx\\Vitis\\2024.1\\bin\\xsct.bat"
set trig [file join $ROOT "tools" "ila_trigger_mrd.tcl"]

# ---- 抓 2：接口核 arm arvalid，XSCT 触发读事务 ----
set_property CONTROL.DATA_DEPTH 2048 $ila_sys
set_property CONTROL.TRIGGER_POSITION 1024 $ila_sys
set arv [lindex [get_hw_probes -of $ila_sys -filter {NAME =~ "*slot_0*arvalid*"}] 0]
puts "ILA_TRIG_PROBE: $arv"
set_property TRIGGER_COMPARE_VALUE eq1'bR $arv
run_hw_ila $ila_sys
puts "ILA_ARMED: 等待 XSCT 触发读事务..."
if {[catch {exec cmd /c $xsct $trig} res]} { puts "ILA_XSCT_WARN: $res" } else { puts "ILA_XSCT: $res" }
if {[catch {wait_on_hw_ila -timeout 60 $ila_sys} msg]} {
    puts "ILA_WAIT_TIMEOUT: $msg（强抓保底）"
    catch {run_hw_ila -trigger_now $ila_sys}
    catch {wait_on_hw_ila $ila_sys}
}
dump_ila $ila_sys [file join $OUT snap_read.csv]
puts "ILA_SNAP2: snap_read.csv（M02 读事务波形）"

# ---- 抓 3：接口核 arm awvalid，XSCT 触发写事务 ----
set awv [lindex [get_hw_probes -of $ila_sys -filter {NAME =~ "*slot_0*awvalid*"}] 0]
if {$awv ne ""} {
    set_property TRIGGER_COMPARE_VALUE eq1'bR $awv
    run_hw_ila $ila_sys
    puts "ILA_ARMED_AW: 等待 XSCT 触发写事务..."
    if {[catch {exec cmd /c $xsct $trig} res]} { puts "ILA_XSCT_WARN: $res" } else { puts "ILA_XSCT: $res" }
    if {[catch {wait_on_hw_ila -timeout 60 $ila_sys} msg]} {
        puts "ILA_WAIT_TIMEOUT: $msg（强抓保底）"
        catch {run_hw_ila -trigger_now $ila_sys}
        catch {wait_on_hw_ila $ila_sys}
    }
    dump_ila $ila_sys [file join $OUT snap_write.csv]
    puts "ILA_SNAP3: snap_write.csv（M02 写事务波形）"
}

close_hw_target
puts "ILA_GRAB_DONE"
exit
