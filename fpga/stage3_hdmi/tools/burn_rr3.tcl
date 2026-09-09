# burn_rr3.tcl — rr3 版一键上板（默认策略+修订③约束）：烧 bit → 恢复低有效极性(reg=3) → 重灌 DDR 权重/rom → 部署 M5b 固件
# 背景：cam_pwr 继电器**低有效**（pin=0=相机开，2026-07-24 0x48 调试总线硅上实锤）。
# 烧录后寄存器复位为 1（pol=0），自动序列前 10s pin=0（低有效=相机开）、之后 pin=1（相机关）——
# 必须尽快写 reg=3 让 RUN 段 pin=0 保持相机供电；自动序列 10s 断电铁律天然满足。
# 2026-07-24 两条铁律（引擎 job0 假挂死事件）：
#   ① fpga -f 重配置期间 MIG 刷新中断 → DDR weights/rom 大规模 bit 翻转（实测 14~16%），
#     每次烧板后必须重灌（本脚本已内置，+~2min）；
#   ② dow 前必须 rst -processor——重配置后跑飞的 MB 总线接口带野状态进固件会假挂死。
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat burn_b14.tcl'
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_rr3" "stage3_hdmi_top.bit"]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set A_WT  [file normalize [file join $ROOT ".." "stage3" "assets" "mem_weights.bin"]]
set A_ROM [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp.bin"]]

puts "BURNB14: bit=[file exists $BIT] elf=[file exists $ELF]"
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "BURNB14: fpga 烧录完成"
after 1500

targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
# M5d-TFLOAD v2（tf_ok = ld_done|bypass|ld_err）：无卡 ~10s init_timeout 置 err 放行 MB；
# MB 扣复位期间 MDM 读/写/stop 全拒（held in reset），bypass 写不进——必须轮询 stop 等放行。
# 上限 40s（init_timeout 10s + 复位序列裕量 + 插卡时 SD 初始化时间）。
set ok 0
for {set i 0} {$i < 20} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
if {!$ok} { puts "BURNB14: 错误：MB 40s 未放行（tf_ok 门控异常，查 0x90 需 MB stopped）"; exit 1 }
puts "BURNB14: MB 已放行（约 [expr {($i+1)*2}]s；无卡 err 通道或卡加载完成）"
after 200
# 放行后写 bypass 持久旁路（rst -system 会清 bypass 与 tf_loader err，必须在所有系统复位之后写）
mwr -force 0x44A00094 0x2
puts "BURNB14: TF bypass=1（开发旁路放行 MB；产品态插卡自动加载，勿写此位）"
puts "BURNB14: TF_STAT(0x90)=[mrd -force 0x44A00090 1]"
puts "BURNB14: TF_BOOT(0x94)=[mrd -force 0x44A00094 1]"
# 低有效极性：pin=0=开。RUN 段 35s 后到来前写好（自动段 xor 同样生效）
mwr -force 0x44A00044 3
puts "BURNB14: cam_pwr reg=3（pol=1 低有效，pin=0=相机开）"

# DDR 权重/rom 重灌（重配置衰变修复，~2min）
puts "BURNB14: 灌 mem_weights（31MB）..."
mwr -force -bin -file $A_WT 0x80080000 8042496
puts "BURNB14: weights 首字 = [mrd -force 0x80080000 1]（期望 00295325）"
puts "BURNB14: 灌 rom_bmp（RLE 稀疏压缩流, Phase 1d-E, 56380 字）..."
mwr -force -bin -file $A_ROM 0x8A000000 56380
puts "BURNB14: rom 首字 = [mrd -force 0x8A000000 1]（RLE hdr, 期望 00400000）"
set A_ROM3 [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp3.bin"]]
puts "BURNB14: 灌 rom_bmp3（v3 差分流, 73617 字）@0x8A040000..."
mwr -force -bin -file $A_ROM3 0x8A040000 73617

# 部署固件
rst -processor
dow $ELF
puts "BURNB14: fw dow 完成，con"
con
after 1500
catch {stop}
puts "BURNB14: DBG48 = [mrd -force 0x44A00048 1]"
con
puts "BURNB14: 完成（GVCP 于 +35s 启动；相机 boot 30-60s；~+100s 后判活）"
exit
