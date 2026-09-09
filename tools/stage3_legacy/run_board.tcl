# run_board.tcl — M4c 步骤 6：stage-3 上板（烧录 + DDR 预灌 + 启动固件）
# 用法（JTAG 接板、板上电、本目录下）：
#   cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat run_board.tcl'
# UART：板载 USB-UART，115200 8N1（串口工具另开，观察固件进度）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
set ELF   [file join $ROOT "fw" "build" "stage3_fw.elf"]
set A_IN  [file join $ROOT "assets" "mem_input.bin"]
set A_WT  [file join $ROOT "assets" "mem_weights.bin"]
set A_ROM [file join $ROOT "assets" "rom_blob.bin"]

puts "RUNBD: bit=[file exists $BIT] elf=[file exists $ELF] in=[file size $A_IN] wt=[file size $A_WT] rom=[file size $A_ROM]"

connect
# ---- 烧 FPGA ----
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RUNBD: fpga 烧录完成，等 MIG 校准..."
after 2000

# ---- 选 MicroBlaze（经 MDM） ----
targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 1000

# ---- DDR 预灌（MB 视图字节地址；engine 字地址 = (addr-0x8000_0000)/32） ----
# mem_input.bin  @字 0x000000  -> 0x8000_0000（73728 字）
# mem_weights.bin@字 0x004000  -> 0x8008_0000（8042496 字，约 31MB，JTAG 慢，耐心）
# rom_blob.bin   @0x8400_0000（固件资产区，344082 字）
puts "RUNBD: 灌 mem_input..."
mwr -bin -file $A_IN 0x80000000 73728
set chk [mrd 0x80000000]
puts "RUNBD: mem_input 首字回读 = $chk"

puts "RUNBD: 灌 mem_weights（31MB，预计 10~30 分钟）..."
mwr -bin -file $A_WT 0x80080000 8042496
set chk [mrd 0x80080000]
puts "RUNBD: mem_weights 首字回读 = $chk"

puts "RUNBD: 灌 rom_blob..."
mwr -bin -file $A_ROM 0x84000000 344082
set chk [mrd 0x84000000]
puts "RUNBD: rom_blob 首字回读 = $chk"

# ---- 下载固件并启动 ----
rst -processor
dow $ELF
puts "RUNBD: elf 下载完成，启动固件（UART 看进度）"
con

puts "RUNBD: 完成。固件跑完后（UART: ALL 139 JOBS DONE）执行 dump_board.tcl 取输出对拍。"
