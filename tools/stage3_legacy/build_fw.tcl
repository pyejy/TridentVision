# build_fw.tcl — M4c 步骤 5：stage-3 Vitis 平台 + MicroBlaze 固件构建
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat build_fw.tcl'（在本目录下）
# 输入：../stage3/stage3_top.xsa；输出：stage3_vitis/stage3_fw/.../stage3_fw.elf
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set WS    [file join $ROOT "stage3_vitis"]
set XSA   [file join $ROOT "stage3_top.xsa"]
set SRC   [file join $ROOT "fw" "src"]
set GEN   [file join $ROOT "fw" "generated"]

puts "STAGE3FW: ROOT=$ROOT"
puts "STAGE3FW: XSA=$XSA"
if {![file exists $XSA]} { error "XSA 不存在: $XSA" }

setws $WS

# ---- 平台（standalone on microblaze_0） ----
if {[catch {platform create -name stage3_plat -hw $XSA -proc microblaze_0 -os standalone} msg]} {
    puts "STAGE3FW: platform create 返回: $msg（尝试直接 active）"
}
platform active stage3_plat
platform generate
puts "STAGE3FW: platform generated"
puts [platform list]

# ---- BSP：stdin/stdout → axi_uartlite_0 ----
domain active standalone_domain
bsp config stdin  axi_uartlite_0
bsp config stdout axi_uartlite_0
bsp regenerate

# ---- 应用（app 元数据易损坏：存在则删了重建，幂等） ----
if {[file exists [file join $WS "stage3_fw"]]} {
    file delete -force [file join $WS "stage3_fw"]
    catch {exec rm -rf [file join $WS ".metadata"]}
}
app create -name stage3_fw -platform stage3_plat -domain standalone_domain \
    -template {Empty Application(C)} -lang c
# 源：src（main.c）+ generated（prog_table.h）
importsources -name stage3_fw -path $SRC -soft-link
importsources -name stage3_fw -path $GEN -soft-link

app build -name stage3_fw

set elf [file join $WS "stage3_fw" "Debug" "stage3_fw.elf"]
if {[file exists $elf]} {
    puts "STAGE3FW: OK elf=$elf size=[file size $elf]"
} else {
    error "STAGE3FW: 构建失败，未见 $elf"
}
