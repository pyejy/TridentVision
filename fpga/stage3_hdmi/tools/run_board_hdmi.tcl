# run_board_hdmi.tcl — M4D 线 2：stage3_hdmi 上板（烧录 + DDR 预灌 + 启动固件）
# 用法（JTAG 接板、板上电、本目录下）：
#   cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat run_board_hdmi.tcl'
# UART：板载 USB-UART，115200 8N1（另开串口工具，等 "DISPLAY READY"）
# HDMI：接显示器，640x480@60，黑底中央 384x384 测试图 + 白色检测框
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
# 资产 bin 直接复用线 1（内容相同）
set A_IN  [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
set A_WT  [file normalize [file join $ROOT ".." "stage3" "assets" "mem_weights.bin"]]
set A_ROM [file normalize [file join $ROOT ".." "stage3" "assets" "rom_blob.bin"]]

puts "RUNBD: bit=[file exists $BIT] elf=[file exists $ELF] in=[file size $A_IN] wt=[file size $A_WT] rom=[file size $A_ROM]"

connect
# ---- 烧 FPGA ----
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RUNBD: fpga 烧录完成，等 MIG 校准 + video_locked..."
after 2000

# ---- 选 MicroBlaze（经 MDM） ----
targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 1000

# 关键修复（线 1 实证）：批量写/下载前必须显式 halt MB——rst 后 MB 自由跑飞，
# 经处理器批量写会静默失败；halt 后一切正常。顺便加 -force 与状态回读。
# 2026-07-23：stop 在"Already stopped"时会抛硬错误中断脚本，必须 catch。
catch {stop}
after 200
set st [state]
puts "RUNBD: MB state = $st"
if {![string match -nocase "*stopped*" $st]} {
    catch {stop}
    after 200
    set st [state]
    puts "RUNBD: MB state(2) = $st"
    if {![string match -nocase "*stopped*" $st]} { puts "RUNBD: halt 失败，中止"; exit 1 }
}

# ---- DDR 预灌（MB 视图字节地址；engine 字地址 = (addr-0x8000_0000)/32） ----
# mem_input.bin  @字 0x000000  -> 0x8000_0000（73728 字）
# mem_weights.bin@字 0x004000  -> 0x8008_0000（8042496 字，约 31MB，JTAG 慢，耐心）
# rom_blob.bin   @0x8A00_0000（线 2 挪位：让位帧缓冲 0x8400_0000，344082 字）
# 帧缓冲 0x8400_0000 不用灌：固件 fb_init_image() 自己画
puts "RUNBD: 灌 mem_input..."
mwr -force -bin -file $A_IN 0x80000000 73728
set chk [mrd -force 0x80000000]
puts "RUNBD: mem_input 首字回读 = $chk"

puts "RUNBD: 灌 mem_weights（31MB，预计 10~30 分钟）..."
mwr -force -bin -file $A_WT 0x80080000 8042496
set chk [mrd -force 0x80080000]
puts "RUNBD: mem_weights 首字回读 = $chk"

puts "RUNBD: 灌 rom_blob @0x8A000000..."
mwr -force -bin -file $A_ROM 0x8A000000 344082
set chk [mrd -force 0x8A000000]
puts "RUNBD: rom_blob 首字回读 = $chk"

# ---- 下载固件并启动 ----
rst -processor
dow $ELF
puts "RUNBD: elf 下载完成，启动固件（UART 看进度，等 '=== DISPLAY READY (n boxes) ==='）"
con

puts "RUNBD: 完成。UART 打印各框 score/坐标；HDMI 应显示 384x384 测试图 + 白框。"
