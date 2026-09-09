# grab_ila2.tcl — 抓事务波形（密集触发版）
# system_ila arm 于 slot_0_arvalid==1；XSCT 循环 200 次 mrd 制造密集 AR
# 同步 ila_0 arm 于 probe0 txd(bit2)下降沿（若有 TX 活动）
# 若 arm 后事务到达仍不触发 → 事务未到达 M02（终局在 SmartConnect 内部/S00 侧）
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

# ---- 接口核：arm arvalid（电平触发，深度=核上限 2048） ----
set_property CONTROL.DATA_DEPTH 2048 $ila_sys
set_property CONTROL.TRIGGER_POSITION 1024 $ila_sys
set arv [lindex [get_hw_probes -of $ila_sys -filter {NAME =~ "*slot_0*arvalid*"}] 0]
set_property TRIGGER_COMPARE_VALUE eq1'b1 $arv
run_hw_ila $ila_sys
puts "ILA_ARMED: slot_0_arvalid==1, depth=8192"

# ---- 标量核：arm txd 下降沿（bit2 of probe0）；失败不致命 ----
if {$ila_scalar ne ""} {
    set_property CONTROL.DATA_DEPTH 2048 $ila_scalar
    set_property CONTROL.TRIGGER_POSITION 1024 $ila_scalar
    set p0 [lindex [get_hw_probes -of $ila_scalar -filter {NAME =~ "*xlconcat*"}] 0]
    if {$p0 ne ""} {
        if {[catch {set_property TRIGGER_COMPARE_VALUE eq3'b0xx $p0} e]} { puts "ILA_SCALAR_TRIG_WARN: $e" }
        catch {run_hw_ila $ila_scalar}
        puts "ILA_SCALAR_ARMED: txd==0 触发"
    }
}

after 500
set xsct "D:\\Xilinx\\Vitis\\2024.1\\bin\\xsct.bat"
set trig [file join $ROOT "tools" "ila_trigger_loop.tcl"]
puts "ILA: 启动 XSCT 密集事务..."
if {[catch {exec cmd /c $xsct $trig} res]} { puts "ILA_XSCT_WARN: $res" } else { puts "ILA_XSCT: $res" }

# 等触发（-timeout 单位按秒；若卡死由外层看门狗杀）
if {[catch {wait_on_hw_ila -timeout 90 $ila_sys} msg]} {
    puts "ILA_SYS_NOTRIG: $msg（arvalid 从未出现？强抓静态）"
    catch {run_hw_ila -trigger_now $ila_sys}
    catch {wait_on_hw_ila $ila_sys}
}
dump_ila $ila_sys [file join $OUT snap_read.csv]
puts "ILA_SNAP2: snap_read.csv"

# ---- 写事务抓：arm awvalid ----
set awv [lindex [get_hw_probes -of $ila_sys -filter {NAME =~ "*slot_0*awvalid*"}] 0]
if {$awv ne ""} {
    set_property TRIGGER_COMPARE_VALUE eq1'b1 $awv
    run_hw_ila $ila_sys
    puts "ILA_ARMED_AW: slot_0_awvalid==1"
    after 300
    if {[catch {exec cmd /c $xsct $trig} res]} { puts "ILA_XSCT_WARN: $res" } else { puts "ILA_XSCT: $res" }
    if {[catch {wait_on_hw_ila -timeout 90 $ila_sys} msg]} {
        puts "ILA_SYS_NOTRIG_AW: $msg（强抓）"
        catch {run_hw_ila -trigger_now $ila_sys}
        catch {wait_on_hw_ila $ila_sys}
    }
    dump_ila $ila_sys [file join $OUT snap_write.csv]
    puts "ILA_SNAP3: snap_write.csv"
}

# ---- 标量核结果（若触发） ----
if {$ila_scalar ne ""} {
    if {[catch {wait_on_hw_ila -timeout 10 $ila_scalar} msg]} {
        puts "ILA_SCALAR_NOTRIG: txd 恒电平，强抓"
        catch {run_hw_ila -trigger_now $ila_scalar}
        catch {wait_on_hw_ila $ila_scalar}
    }
    dump_ila $ila_scalar [file join $OUT snap_txd.csv]
    puts "ILA_SNAP4: snap_txd.csv"
}

close_hw_target
puts "ILA_GRAB_DONE"
exit
