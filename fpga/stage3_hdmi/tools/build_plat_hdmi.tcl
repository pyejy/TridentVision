# build_plat_hdmi.tcl — M4D 线 2：stage3_hdmi Vitis 平台 + BSP 构建（只取 BSP，供 mb-gcc 直编）
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat build_plat_hdmi.tcl'（在本目录下）
# 输入：../stage3_hdmi_top.xsa；输出：stage3_vitis/tv3h_plat/.../bsp/microblaze_0/{include,lib}
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set WS    [file join $ROOT "stage3_vitis"]
set XSA   [file join $ROOT "stage3_hdmi_top.xsa"]

puts "TV3HFW: ROOT=$ROOT"
puts "TV3HFW: XSA=$XSA"
if {![file exists $XSA]} { error "XSA 不存在: $XSA" }

setws $WS

if {[catch {platform create -name tv3h_plat -hw $XSA -proc microblaze_0 -os standalone} msg]} {
    puts "TV3HFW: platform create 返回: $msg（尝试直接 active）"
}
platform active tv3h_plat
platform generate
puts "TV3HFW: platform generated"

domain active standalone_domain
bsp config stdin  axi_uartlite_0
bsp config stdout axi_uartlite_0
bsp regenerate
platform generate -domains standalone_domain
puts "TV3HFW: bsp built"
