# run_board_v2.tcl — 线 1 上板 v2：所有 mwr 加 -force（绕开 xsct 内存区域保护静默跳过）
# 与 run_board.tcl 唯一区别：mwr -force；其余流程不变。
# 用法（JTAG 接板、板上电、本目录下）：
#   cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat run_board_v2.tcl'
# 前置确认：LED A23(locked)/A24(calib_done) 均亮；串口 115200 8N1 已开。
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
catch {stop}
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

# ---- DDR 预灌（全部 -force；每段首字回读必须命中期望值，不命中即停） ----
# 期望首字：input=00250000 weights=00295325 rom_blob=00BC835A
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

# 灌前先做 16 字"探针写"鉴别 -bin 通道：写文件头 16 字到目标，逐字回读比对；
# 不通过立即中止（避免 32MB 白灌半小时）。通过后才灌全段，全段后再验头 4 字。
proc preload {tag file addr words exp4} {
    puts "RUNBD: ${tag} 探针写头 16 字..."
    mwr -force -bin -file $file $addr 16
    set bad 0
    for {set i 0} {$i < 4} {incr i} {
        set got [_hexof [mrd -force [expr {$addr+$i*4}]]]
        set exp [lindex $exp4 $i]
        puts "RUNBD: ${tag} 头字$i = $got（期望 $exp）"
        if {$got ne $exp} { set bad 1 }
    }
    if {$bad} { puts "RUNBD: ${tag} 探针写失败——-bin 通道不可用，中止！改用 run_board_v3.tcl（dow -data 通道）" ; exit 1 }
    puts "RUNBD: ${tag} 探针 OK，灌全段（$words 字）..."
    mwr -force -bin -file $file $addr $words
    for {set i 0} {$i < 4} {incr i} {
        set got [_hexof [mrd -force [expr {$addr+$i*4}]]]
        if {$got ne [lindex $exp4 $i]} { puts "RUNBD: ${tag} 全段回验失败 @$i，中止！" ; exit 1 }
    }
    puts "RUNBD: ${tag} OK"
}

preload mem_input   $A_IN  0x80000000 73728   {00250000 0000004A 00000000 00000000}
puts "RUNBD: 灌 mem_weights（31MB，预计 10~30 分钟）..."
preload mem_weights $A_WT  0x80080000 8042496 {00295325 00000000 00000000 00000000}
preload rom_blob    $A_ROM 0x84000000 344082  {00BC835A 0189EAF9 00FCD3CB 0097E0E2}

# ---- 下载固件并启动 ----
rst -processor
dow $ELF
# dow 后验证复位向量与 .text 首字（LMB 0x0 应为 imm 0x8800=b0008800）
puts "RUNBD: vectors 回读 = [mrd -force 0x00000000 2]（期望 b0008800 开头）"
puts "RUNBD: .text 首字 = [mrd -force 0x88000000]（应非 0）"
puts "RUNBD: 启动固件（UART 看进度，等 '=== FW: ALL 139 JOBS DONE ==='）"
con
puts "RUNBD: 完成。跑完后执行 dump_board.tcl 取输出对拍。"
