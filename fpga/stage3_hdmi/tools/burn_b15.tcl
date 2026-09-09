# burn_b15.tcl — M5d-TFLOAD v2 硅上验证专用烧板：烧 bit → cam_pwr 极性 → **不灌 weights/rom**
# （让 tf_loader 从 TF 卡自举加载；bypass 保持 0=产品态语义）
# 与 burn_b14 的差异：跳过 DDR 预灌 + 不置 bypass + 加载耗时取自 prog_sec。
# v2 适配（tf_ok = ld_done|bypass|ld_err）：加载期 MB 扣复位 → MDM 全拒，
#   0x90 在 MB 总线上同样读不到——只能盲等放行；放行时刻≈加载完成时刻，
#   prog_sec 保留精确加载耗时（rst -system 会重启 loader 清零 prog_sec，故不用）。
# 前置：TF 卡已用 tools/gen_tf_image.py + docs/TF_CARD_WINDOWS_FLASH.md 写好并插入。
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat burn_b15.tcl'
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]

puts "BURNB15: bit=[file exists $BIT] elf=[file exists $ELF]（TF 自举验证，不灌 DDR）"
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "BURNB15: fpga 烧录完成（tf_loader 自启；加载期 MB 扣复位，盲等放行）"
after 1500

targets -set -filter {name =~ "*MicroBlaze #*"}
# 轮询 stop 等放行：插卡时 ld_done=1 放行（估 18-21s）；卡坏/无卡 err 通道 ~10-40s。上限 90s。
set ok 0
for {set i 0} {$i < 45} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
if {!$ok} { puts "BURNB15: 错误：MB 90s 未放行（loader 卡死？查 SD 卡/焊接）"; exit 1 }
puts "BURNB15: MB 已放行（约 [expr {($i+1)*2}]s = 自举总耗时上界）"
after 200
puts "BURNB15: TF_STAT(0x90)=[mrd -force 0x44A00090 1]（bit31 done / bit30 err / [29:26] err_code / [25:22] state / [21:18] retry / [17:0] prog_sec）"

# 低有效极性（放行后写）
mwr -force 0x44A00044 3
puts "BURNB15: cam_pwr reg=3（pol=1 低有效，pin=0=相机开）"

# TF 卡加载结果核验：DDR 内容必须来自 TF 卡（本脚本未灌）
puts "BURNB15: DDR weights 首字 = [mrd -force 0x80080000 1]（期望 00295325，来自 TF 卡）"
puts "BURNB15: DDR rom3 首字 = [mrd -force 0x8A040000 1]"

# 部署固件（loader done → tf_ok=1 → MB 已放行；dow 后 con 即从 0x0 自启）
rst -processor
dow $ELF
puts "BURNB15: fw dow 完成，con"
con
after 1500
catch {stop}
puts "BURNB15: TF_STAT = [mrd -force 0x44A00090 1]"
puts "BURNB15: DBG48  = [mrd -force 0x44A00048 1]"
con
puts "BURNB15: 完成（后续四帧闸门验证权重来自 TF 卡）"
exit
