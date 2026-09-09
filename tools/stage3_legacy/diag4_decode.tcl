# diag4_decode.tcl — 判别"从机死" vs "SmartConnect DECERR"
# 原理：
#   A) engine_axil_cfg 的 default 读分支返回 0xDEAD00|idx —— 读 0x44A00010 若得 DEAD0004
#      ⇒ M01 通路 + cfg 从机 + peripheral_aresetn 全部健康（cfg rst_n=peripheral_aresetn）
#   B) 未映射地址 0x50000000 建立 DECERR 基线：若它也"干净返回 0"⇒ XSCT 对 DECERR 显示 0，
#      uartlite STATUS=0 即等同于 DECERR ⇒ M02 解码/通路问题而非从机复位
#   C) CTRL(0x4060000C)写读回环 + ROM_ADDR(0x44A0003C)写读回环：写通路判别
# 用法：板子断电重上电后，cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat diag4_decode.tcl'
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set BIT  [file join $ROOT "vivado" "TridentVision_stage3.runs" "impl_1" "stage3_top.bit"]
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
proc _probe {name addr expect} {
    set r [catch {mrd -force $addr} msg]
    if {$r} { puts "DIAG4: $name @$addr = <ERR: $msg>（期望 $expect）" } \
    else    { puts "DIAG4: $name @$addr = [_hexof $msg]（期望 $expect）" }
}

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
after 2000
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts "DIAG4: MB state = [state]"

# ---- 0. 健康对照：DDR scratch（证明会话/MB/SmartConnect S02→M00 正常）----
mwr -force 0x80100000 0x12345678
_probe "DDR scratch   " 0x80100000 12345678

# ---- 1. DECERR 基线：绝对未映射地址 ----
_probe "UNMAPPED      " 0x50000000 "DECERR基线(报错或0)"

# ---- 2. cfg 活性探针（default 分支指纹）----
_probe "CFG default   " 0x44A00010 DEAD0004
_probe "CFG CTRL      " 0x44A00000 00000000
_probe "CFG ROM_ADDR  " 0x44A0003C 00000000

# ---- 3. cfg 写读回环（ROM_ADDR 是 RW）----
mwr -force 0x44A0003C 0x00000123
_probe "CFG ROM_ADDR后写" 0x44A0003C 00000123
mwr -force 0x44A0003C 0x00000000

# ---- 4. uartlite 探针 ----
_probe "UART STATUS   " 0x40600008 00000004
mwr -force 0x4060000C 0x00000001
_probe "UART CTRL回读 " 0x4060000C 00000001
mwr -force 0x4060000C 0x00000000

# ---- 5. 结论速查 ----
puts "DIAG4: --------------------------------------------------------"
puts "DIAG4: 判读表："
puts "DIAG4:  CFG default=DEAD0004          ⇒ M01/cfg/peripheral_aresetn 全活"
puts "DIAG4:  UNMAPPED 干净0 且 UART 干净0   ⇒ uartlite 被 DECERR（M02 解码/通路）"
puts "DIAG4:  UNMAPPED 报错 且 UART 干净0    ⇒ uartlite 应答了但数据=0（从机侧）"
puts "DIAG4:  UART CTRL回读=00000001        ⇒ uartlite 写通路活，查 TX/时钟"
puts "DIAG4: 完成"
exit
