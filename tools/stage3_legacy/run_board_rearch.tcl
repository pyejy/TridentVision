# run_board_rearch.tcl — REARCH-v1 一键上板（烧 bit + 灌 DDR + 起固件 + 帧率日志）
# 基于 run_board_v3.tcl（dow -data 预灌通道，绕开 mwr -bin 的 T1/T2 失败案）。
# 前置：
#   1. bitstream = ReLU 内容版 lut_silu_*.mem 重建（tools/gen_relu_lut.py + start_rebuild_relu.py）
#   2. 资产 = tools/gen_stage3_assets_rearch.py（training/export/sim_net → assets/*.bin + prog_table.h）
#   3. 固件 = tools/build_fw_gcc.sh（fw/build/stage3_fw.elf，NJOBS=85 + cyc 统计 + 连续帧）
# 用法（JTAG 接板、板上电、本目录下）：
#   cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat run_board_rearch.tcl'
# 跑起来后 UART（115200）看：
#   === FW: ALL 85 JOBS DONE === → [STAT] cyc_tot/cyc_mac/util/engine_ms → [FRAME] n ...
#   [FRAME] 行率即实测 fps；主机侧 uart_listen.py 打时间戳更准。
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
set ELF   [file join $ROOT "fw" "build" "stage3_fw.elf"]
set A_IN  [file join $ROOT "assets" "mem_input.bin"]
set A_WT  [file join $ROOT "assets" "mem_weights.bin"]
set A_ROM [file join $ROOT "assets" "rom_blob.bin"]
set A_RLE [file join $ROOT "assets" "rom_rle.bin"]

puts "RUNBD: bit=[file exists $BIT] elf=[file exists $ELF] in=[file size $A_IN] wt=[file size $A_WT] rom=[file size $A_ROM] rle=[file size $A_RLE]"
# 资产规模哨兵：REARCH 口径（input 294912B / weights 10187776B / rom 884736B / rle 157076B）
if {[file size $A_WT] != 10187776} { puts "RUNBD: mem_weights.bin 不是 REARCH 85-job 资产（应 10187776B），中止"; exit 1 }
if {[file size $A_ROM] != 884736}  { puts "RUNBD: rom_blob.bin 不是 REARCH 85-job 资产（应 884736B），中止"; exit 1 }
if {[file size $A_RLE] != 157076}  { puts "RUNBD: rom_rle.bin 不是杠杆 E 资产（应 157076B=85 字表+39184 字流），中止"; exit 1 }

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RUNBD: fpga 烧录完成（ReLU-LUT 版），等 MIG 校准..."
after 2000

targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 1000

# 关键修复（沿用 v3）：批量写/下载前必须显式 halt MB（rst 后 MB 自由跑飞，
# 经处理器批量写会静默失败——20:48 事故根因，diag2 已实证）。
# 幂等：MB 本就已停时 stop 会抛 "Already stopped"，catch 吞掉后统一用 state 判定。
catch {stop}
after 200
set st [state]
puts "RUNBD: MB state = $st"
if {![string match -nocase "*stopped*" $st]} {
    puts "RUNBD: 未能 halt MB，重试..."
    catch {stop}
    after 200
    set st [state]
    puts "RUNBD: MB state(2) = $st"
    if {![string match -nocase "*stopped*" $st]} { puts "RUNBD: halt 失败，中止"; exit 1 }
}

proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }

proc preload_data {tag file addr exp4} {
    puts "RUNBD: <${tag}> dow -data 灌入..."
    dow -data $file $addr
    set bad 0
    for {set i 0} {$i < 4} {incr i} {
        set got [_hexof [mrd -force [expr {$addr+$i*4}]]]
        set exp [lindex $exp4 $i]
        puts "RUNBD: <${tag}> 头字$i = $got（期望 $exp）"
        if {$got ne $exp} { set bad 1 }
    }
    if {$bad} { puts "RUNBD: <${tag}> 回验失败，中止！" ; exit 1 }
    puts "RUNBD: <${tag}> OK"
}

# 头字来自 tools/rearch_head_words.json（gen_stage3_assets_rearch.py 生成）
preload_data mem_input   $A_IN  0x80000000 {00250000 0000004A 00000000 00000000}
puts "RUNBD: 灌 mem_weights（10MB，预计 3~10 分钟）..."
preload_data mem_weights $A_WT  0x80080000 {00FBCFEE 00000000 00000000 00000000}
preload_data rom_blob    $A_ROM 0x84000000 {0194C57B 03118487 035BC63F 03D19882}
preload_data rom_rle     $A_RLE 0x84100000 {00000055 00000097 00000119 0000019B}

rst -processor
dow $ELF
puts "RUNBD: vectors 回读 = [mrd -force 0x00000000 2]（期望 b0008800 开头）"
puts "RUNBD: .text 首字 = [mrd -force 0x88000000]（应非 0）"
puts "RUNBD: 启动固件（UART 115200 看进度，等 FW JOBS DONE 横幅与统计帧日志）"
con
puts "RUNBD: 完成。帧率稳定后 Ctrl-C 断 uart_listen；对拍可选 dump_board 流程比对 golden_int/tb96。"
