# verify_fix.tcl — axi_interconnect 换拓扑后 2 分钟快速验证（2026-07-23）
# 判据（全部过才算修复）：
#   T1 uartlite STATUS @0x40600008 = 0x00000004（空闲 TX_EMPTY）
#   T2 uartlite CTRL   @0x4060000C 写 0x10 读回 0x10，再写 0x00（写通路）
#   T3 CFG default     @0x44A00010 = 0xDEAD0004（RTL 内建指纹 DEAD_0000|ARADDR[7:2]）
#   T4 CFG rom_addr    @0x44A0003C 写 0xABC 读回 0x00000ABC（写通路）
#   T5 DDR 别名消失：写 0x40600008 魔法值后 DDR 0x80600008 内容不变
#   T6 TX FIFO 发 'UUU'：串口工具应收到（物理链路终验）
# 用法（JTAG 接板、板上电、本目录下）：
#   cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat verify_fix.tcl'
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
puts "VFIX: bit=[file exists $BIT] $BIT"

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "VFIX: fpga 烧录完成，等 MIG 校准..."
after 2000

targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "VFIX: state=[state]"

proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
set fail 0
proc check {name got want} {
    global fail
    if {$got eq $want} { puts "VFIX: [format %-42s $name] PASS ($got)" } \
    else { puts "VFIX: [format %-42s $name] FAIL got=$got want=$want"; incr fail }
}

# T1: uartlite STATUS 空闲应 0x04
check "T1 uartlite STATUS=0x04" [_hexof [mrd -force 0x40600008]] "00000004"

# T2: uartlite CTRL 写读回环（0x10=INTR_EN，写完清回 0）
mwr -force 0x4060000C 0x10
check "T2 uartlite CTRL 写读" [_hexof [mrd -force 0x4060000C]] "00000010"
mwr -force 0x4060000C 0x00

# T3: CFG 指纹
check "T3 CFG default=DEAD0004" [_hexof [mrd -force 0x44A00010]] "DEAD0004"

# T4: CFG rom_addr 写读回环
mwr -force 0x44A0003C 0xABC
check "T4 CFG rom_addr 写读" [_hexof [mrd -force 0x44A0003C]] "00000ABC"
mwr -force 0x44A0003C 0x0

# T5: DDR 别名消失（写 STATUS 地址魔法值，DDR 对应位置不得变）
set v0 [_hexof [mrd -force 0x80600008]]
mwr -force 0x40600008 0xDEADBEEF
set v1 [_hexof [mrd -force 0x80600008]]
check "T5 STATUS 写后仍=0x04" [_hexof [mrd -force 0x40600008]] "00000004"
if {$v1 eq $v0} { puts "VFIX: T5 DDR 别名消失（0x80600008 保持 $v0）      PASS" } \
else { puts "VFIX: T5 DDR 别名仍在！$v0 -> $v1                        FAIL"; incr fail }

# T6: TX FIFO 发 'UUU'（串口 115200 8N1 应收到）
mwr -force 0x40600004 0x55
mwr -force 0x40600004 0x55
mwr -force 0x40600004 0x55
puts "VFIX: T6 已发 'UUU'，请看串口工具（收到=物理链路+uartlite 全活）"

puts "VFIX: ================= 失败项 = $fail ================="
exit
