# diag_board.tcl — 线 1 上板失败分层诊断（只读+小范围划痕测试，不改设计）
# 用法：烧录 bit 后（不必跑 run_board.tcl），cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat diag_board.tcl'
# 分层：L0 JTAG/MDM→MB → L1 LMB(MB 本地总线) → L2 DDR(MB→SMC→MIG) → L3 CFG/UART 外设域
# 每层 PASS/FAIL 直接定位故障段。划痕地址选在预灌区之外，不污染资产。
connect
after 500
puts "DIAG: targets = [targets]"
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "DIAG: 当前目标 = [targets]"

# mrd 输出形如 "80100000:   A5A5A5A5"，提取末尾十六进制
proc _hexof {s} {
    if {[regexp {([0-9A-Fa-f]{8})\s*$} $s -> h]} { return [string toupper $h] }
    return "<$s>"
}

# ---- L0：MB 调试链路是否活着 ----
puts "== L0: MB halt/state =="
if {[catch {stop} msg]} { puts "DIAG: L0 FAIL stop: $msg" } else { puts "DIAG: L0 stop OK" }
if {[catch {rrd pc} msg]} { puts "DIAG: L0 FAIL rrd pc: $msg" } else { puts "DIAG: L0 PC = $msg" }
if {[catch {state} msg]} { puts "DIAG: L0 state: $msg" } else { puts "DIAG: L0 state = $msg" }

# ---- L1：LMB 划痕测试（不经过 SmartConnect/MIG）----
# 若 L1 FAIL：MDM 经处理器访问本身坏了（MB 时钟/复位/debug 配置）
puts "== L1: LMB scratch @0x00000100 =="
if {[catch {
    mwr -force 0x00000100 0xDEADBEEF
    set v [mrd -force 0x00000100]
    puts "DIAG: L1 写 DEADBEEF 读回 $v"
    if {[_hexof $v] eq "DEADBEEF"} {
        puts "DIAG: L1 PASS（MB 本地总线 + 经处理器访问 OK）"
    } else {
        puts "DIAG: L1 FAIL（LMB 写读不一致）"
    }
    mwr -force 0x00000100 0x00000000
} msg]} { puts "DIAG: L1 ERROR: $msg" }

# ---- L2：DDR 单字划痕（MB→SmartConnect(50M→200M CDC)→MIG 全链）----
# 若 L1 PASS 而 L2 FAIL：故障在 SmartConnect CDC 或 MIG AXI 口
puts "== L2: DDR scratch @0x80100000（预灌区外）=="
if {[catch {
    # 先对比默认 mwr 与 -force mwr（鉴别 xsct 内存映射保护问题）
    catch {mwr 0x80100000 0x11111111} e1
    set v0 [mrd -force 0x80100000]
    puts "DIAG: L2 默认 mwr 返回='$e1' 读回 $v0"
    mwr -force 0x80100000 0xA5A5A5A5
    mwr -force 0x80100004 0x5A5A5A5A
    set v1 [mrd -force 0x80100000]
    set v2 [mrd -force 0x80100000]
    puts "DIAG: L2 写 A5A5A5A5 读回#1 $v1 读回#2 $v2"
    # 宽 dump：鉴别写是否窜到邻近地址（AW 窜址）
    puts "DIAG: L2 邻近 dump 0x80100000..0x8010003F:"
    catch {mrd -force 0x80100000 16} dump
    puts "DIAG: L2 dump = $dump"
    if {[_hexof $v1] eq "A5A5A5A5" && [_hexof $v2] eq "A5A5A5A5"} {
        puts "DIAG: L2 PASS（DDR 写读一致且稳定）"
    } elseif {$v1 eq $v2} {
        puts "DIAG: L2 FAIL-STABLE（读回稳定旧值=写入被静默丢弃，查 SMC 时钟域/MIG 写通道）"
    } else {
        puts "DIAG: L2 FAIL-UNSTABLE（两次读不同=CDC 数据损坏，重点查 SmartConnect 时钟关联）"
    }
    # 复位态鉴别：显式 rst -processor 后再测一次（鉴别系统复位未释放）
    catch {rst -processor}
    after 200
    catch {stop}
    mwr -force 0x80100008 0xCAFECAFE
    set v3 [mrd -force 0x80100008]
    puts "DIAG: L2 rst -processor 后写 CAFECAFE 读回 $v3"
    mwr -force 0x80100000 {0 0 0}
} msg]} { puts "DIAG: L2 ERROR: $msg" }

# ---- L2b：预灌三区现状（对照 check_preload 期望值）----
puts "== L2b: 预灌区抽样 =="
foreach {name addr exp} {input 0x80000000 00250000 weights 0x80080000 00295325 romblob 0x84000000 00BC835A} {
    if {[catch {mrd -force $addr} v]} { puts "DIAG: L2b $name ERROR: $v" } else {
        puts "DIAG: L2b $name @$addr = $v（期望 $exp）"
    }
}

# ---- L2c：固件区（若已 dow）----
puts "== L2c: 固件 .text @0x88000000 前 8 字 =="
if {[catch {mrd -force 0x88000000 8} v]} { puts "DIAG: L2c ERROR: $v" } else { puts "DIAG: L2c = $v" }

# ---- L2d：复位向量（LMB 0x0，dow 后应为 imm 0x8800/brai）----
puts "== L2d: .vectors @0x00000000 前 8 字 =="
if {[catch {mrd -force 0x00000000 8} v]} { puts "DIAG: L2d ERROR: $v" } else { puts "DIAG: L2d = $v" }

# ---- L3a：UART 寄存器（50M 域，无 CDC）----
puts "== L3a: uartlite @0x40600000（Rx FIFO/Status）=="
if {[catch {mrd -force 0x40600000 2} v]} { puts "DIAG: L3a ERROR: $v" } else { puts "DIAG: L3a = $v" }

# ---- L3b：CFG AXI-Lite（SmartConnect M01 → 200M ui_clk 域引擎配置口）----
# 若 L2 PASS 而 L3b FAIL：M01 导出路径/引擎侧 CDC 有问题（影响跑网不影响预灌）
puts "== L3b: engine CFG @0x44A00000 =="
if {[catch {mrd -force 0x44A00000 4} v]} { puts "DIAG: L3b ERROR: $v" } else { puts "DIAG: L3b = $v" }

puts "DIAG: 完成。另请肉眼确认 LED：A23=locked(亮)、A24=calib_done(亮)。"
exit
