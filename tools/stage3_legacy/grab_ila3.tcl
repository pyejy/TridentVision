# grab_ila3.tcl — 不依赖触发语义：arm → XSCT 密集事务 → 直接 upload 环形缓冲
# bit 已在 FPGA（上一脚本已 program），本脚本只 connect+refresh，不重烧
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set LTX  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.ltx"]
set OUT  [file join $ROOT "tools" "ila_capture"]
file mkdir $OUT

open_hw_manager
connect_hw_server -url localhost:3121
open_hw_target
set dev [lindex [get_hw_devices xc7k325t*] 0]
current_hw_device $dev
if {[file exists $LTX]} { set_property PROBES.FILE $LTX $dev; refresh_hw_device $dev }
after 500

set ila_sys ""; set ila_scalar ""
foreach i [get_hw_ilas -of $dev] {
    if {[llength [get_hw_probes -of $i -filter {NAME =~ "*slot_0*arvalid*"}]]} { set ila_sys $i } else { set ila_scalar $i }
}
puts "ILA_SYS: $ila_sys ; ILA_SCALAR: $ila_scalar"

proc dump_ila {ila path} {
    set d [upload_hw_ila_data $ila]
    current_hw_ila_data $d
    write_hw_ila_data -force -csv_file $path $d
}

# ---- arm arvalid==1（电平），不 wait ----
set_property CONTROL.DATA_DEPTH 2048 $ila_sys
set_property CONTROL.TRIGGER_POSITION 1024 $ila_sys
set arv [lindex [get_hw_probes -of $ila_sys -filter {NAME =~ "*slot_0*arvalid*"}] 0]
set_property TRIGGER_COMPARE_VALUE eq1'b1 $arv
run_hw_ila $ila_sys
puts "ILA_ARMED_AR"

# ---- 标量核同步 arm txd==0 ----
if {$ila_scalar ne ""} {
    set_property CONTROL.DATA_DEPTH 2048 $ila_scalar
    set p0 [lindex [get_hw_probes -of $ila_scalar -filter {NAME =~ "*xlconcat*"}] 0]
    if {$p0 ne ""} { catch {set_property TRIGGER_COMPARE_VALUE eq3'b0xx $p0}; catch {run_hw_ila $ila_scalar} }
}

after 300
set xsct "D:\\Xilinx\\Vitis\\2024.1\\bin\\xsct.bat"
set trig [file join $ROOT "tools" "ila_trigger_loop.tcl"]
puts "ILA: XSCT 密集事务开始..."
if {[catch {exec cmd /c $xsct $trig} res]} { puts "ILA_XSCT_WARN: $res" } else { puts "ILA_XSCT: $res" }
puts "ILA: XSCT 结束，after 3000 后 upload"
after 3000

# 无论是否触发，trigger_now 强制完成捕获（缓冲含最近 2048 拍）再 upload
catch {run_hw_ila -trigger_now $ila_sys}
if {[catch {wait_on_hw_ila -timeout 30 $ila_sys} m]} { puts "ILA_WAIT_WARN: $m" }
dump_ila $ila_sys [file join $OUT snap_ar.csv]
puts "ILA_SNAP_AR: snap_ar.csv"
if {$ila_scalar ne ""} { catch {run_hw_ila -trigger_now $ila_scalar}; catch {wait_on_hw_ila $ila_scalar}; dump_ila $ila_scalar [file join $OUT snap_txd.csv]; puts "ILA_SNAP_TXD: snap_txd.csv" }

close_hw_target
puts "ILA_GRAB_DONE"
exit
