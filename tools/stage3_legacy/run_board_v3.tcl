# run_board_v3.tcl — 线 1 上板 v3：预灌走 dow -data 通道（绕开 mwr -bin）
# 适用情形：diag2_bulk.tcl 判定 T1/T2（mwr -bin）失败而 T3（dow -data）成功。
# 用法（JTAG 接板、板上电、本目录下）：
#   cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat run_board_v3.tcl'
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
set ELF   [file join $ROOT "fw" "build" "stage3_fw.elf"]
set A_IN  [file join $ROOT "assets" "mem_input.bin"]
set A_WT  [file join $ROOT "assets" "mem_weights.bin"]
set A_ROM [file join $ROOT "assets" "rom_blob.bin"]

puts "RUNBD: bit=[file exists $BIT] elf=[file exists $ELF] in=[file size $A_IN] wt=[file size $A_WT] rom=[file size $A_ROM]"

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RUNBD: fpga 烧录完成，等 MIG 校准..."
after 2000

targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 1000

# 关键修复：批量写/下载前必须显式 halt MB（rst 后 MB 自由跑飞，
# 经处理器批量写会静默失败——20:48 事故根因，diag2 已实证）
stop
after 200
set st [state]
puts "RUNBD: MB state = $st"
if {![string match -nocase "*stopped*" $st]} {
    puts "RUNBD: 未能 halt MB，重试..."
    stop
    after 200
    set st [state]
    puts "RUNBD: MB state(2) = $st"
    if {![string match -nocase "*stopped*" $st]} { puts "RUNBD: halt 失败，中止"; exit 1 }
}

proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

proc preload_data {tag file addr exp4} {
    puts "RUNBD: [$tag] dow -data 灌入..."
    dow -data $file $addr
    set bad 0
    for {set i 0} {$i < 4} {incr i} {
        set got [_hexof [mrd -force [expr {$addr+$i*4}]]]
        set exp [lindex $exp4 $i]
        puts "RUNBD: [$tag] 头字$i = $got（期望 $exp）"
        if {$got ne $exp} { set bad 1 }
    }
    if {$bad} { puts "RUNBD: [$tag] 回验失败，中止！" ; exit 1 }
    puts "RUNBD: [$tag] OK"
}

preload_data mem_input   $A_IN  0x80000000 {00250000 0000004A 00000000 00000000}
puts "RUNBD: 灌 mem_weights（31MB，预计 10~30 分钟）..."
preload_data mem_weights $A_WT  0x80080000 {00295325 00000000 00000000 00000000}
preload_data rom_blob    $A_ROM 0x84000000 {00BC835A 0189EAF9 00FCD3CB 0097E0E2}

rst -processor
dow $ELF
puts "RUNBD: vectors 回读 = [mrd -force 0x00000000 2]（期望 b0008800 开头）"
puts "RUNBD: .text 首字 = [mrd -force 0x88000000]（应非 0）"
puts "RUNBD: 启动固件（UART 看进度，等 '=== FW: ALL 139 JOBS DONE ==='）"
con
puts "RUNBD: 完成。跑完后执行 dump_board.tcl 取输出对拍。"
