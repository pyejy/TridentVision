# diag2_bulk.tcl — 定案第二轮：批量写机制(-bin±force / dow -data) + UART 物理链路
# 用法：bit 已烧（板子现状即可），cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat diag2_bulk.tcl'
# 判别法：每区先灌 0xFFFFFFFF，再批量写 pattern.bin(0xBEE00001..10)，单字回读：
#   回 BEE0xxxx = 落盘 ✓；回 FFFFFFFF = 静默跳过；回 00000000 = 零填充
set TOOLS [file dirname [info script]]
set PAT   [file join $TOOLS pattern.bin]
proc _hexof {s} { if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] } ; return "<$s>" }
proc fill16 {addr v} { for {set i 0} {$i<16} {incr i} { mwr -force [expr {$addr+$i*4}] $v } }
proc peek4 {addr} {
    set r {}
    for {set i 0} {$i<4} {incr i} { lappend r [_hexof [mrd -force [expr {$addr+$i*4}]]] }
    return $r
}
proc verdict {tag got} {
    set w0 [lindex $got 0]
    if {$w0 eq "BEE00001"} { puts "DIAG2: $tag => 落盘 OK ($got)" ; return 1 }
    if {$w0 eq "FFFFFFFF"} { puts "DIAG2: $tag => 静默跳过（写入未执行）($got)" ; return 0 }
    if {$w0 eq "00000000"} { puts "DIAG2: $tag => 零填充（执行了但文件内容没进流）($got)" ; return 0 }
    puts "DIAG2: $tag => 其他 ($got)" ; return 0
}

connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}

# ---- T1：mwr -bin 无 -force ----
fill16 0x80100000 0xFFFFFFFF
catch {mwr -bin -file $PAT 0x80100000 16} e1
puts "DIAG2: T1 mwr -bin(无force) 返回='$e1'"
verdict "T1 -bin 无force" [peek4 0x80100000]

# ---- T2：mwr -bin 带 -force ----
fill16 0x80100100 0xFFFFFFFF
catch {mwr -force -bin -file $PAT 0x80100100 16} e2
puts "DIAG2: T2 mwr -bin(-force) 返回='$e2'"
verdict "T2 -bin -force" [peek4 0x80100100]

# ---- T3：dow -data（备选批量通道）----
fill16 0x80100200 0xFFFFFFFF
catch {dow -data $PAT 0x80100200} e3
puts "DIAG2: T3 dow -data 返回='$e3'"
verdict "T3 dow -data" [peek4 0x80100200]

# ---- T4：uartlite 状态（单字读×3，应为 0x00000004=TX empty）----
for {set i 0} {$i<3} {incr i} { puts "DIAG2: T4 uart STATUS 读#$i = [_hexof [mrd -force 0x40600008]]" }

# ---- T5：绕开固件直接写 TX FIFO（用户在串口工具应看到 'UUU'）----
puts "DIAG2: T5 写 TX FIFO 3 字节 'UUU'，请盯串口工具..."
mwr -force 0x40600004 0x55
after 100
mwr -force 0x40600004 0x55
after 100
mwr -force 0x40600004 0x55
after 100
puts "DIAG2: T5 写完。串口收到 UUU = UART 物理链路 OK；没收到 = uartlite/引脚/复位问题"

# ---- T6：vectors 现状（上次 dow 是否落过盘）----
puts "DIAG2: T6 vectors@0x0 = [_hexof [mrd -force 0x00000000]] [_hexof [mrd -force 0x00000004]]（dow 成功应为 B0008800/B808xxxx）"
puts "DIAG2: 完成"
exit
