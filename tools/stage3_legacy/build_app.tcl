# build_app.tcl — M4c 步骤 5（第二会话）：app 创建 + 编译
# 前提：build_fw.tcl 已生成 stage3_plat（platform generate 完成）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set WS    [file join $ROOT "stage3_vitis"]
set SRC   [file join $ROOT "fw" "src"]
set GEN   [file join $ROOT "fw" "generated"]

setws $WS
catch {platform create -name stage3_plat -hw [file join $ROOT "stage3_top.xsa"] \
    -proc microblaze_0 -os standalone} msg
puts "STAGE3FW: platform create(复用): $msg"
platform active stage3_plat
domain active standalone_domain
bsp config stdin  axi_uartlite_0
bsp config stdout axi_uartlite_0
bsp regenerate

if {[file exists [file join $WS "stage3_fw"]]} {
    file delete -force [file join $WS "stage3_fw"]
}
app create -name stage3_fw -platform stage3_plat -domain standalone_domain \
    -template {Empty Application(C)} -lang c
importsources -name stage3_fw -path $SRC -soft-link
importsources -name stage3_fw -path $GEN -soft-link
app build -name stage3_fw

set elf [file join $WS "stage3_fw" "Debug" "stage3_fw.elf"]
if {[file exists $elf]} {
    puts "STAGE3FW: OK elf=$elf size=[file size $elf]"
} else {
    # 2024.1 部分版本输出到 stage3_fw/_ide 或直接根下，兜底搜索
    set found [glob -nocomplain -directory [file join $WS "stage3_fw"] -tails -types f *.elf]
    if {[llength $found]} {
        puts "STAGE3FW: OK elf=$found"
    } else {
        error "STAGE3FW: 构建失败，未见 elf"
    }
}
