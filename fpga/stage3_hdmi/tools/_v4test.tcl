# _v4test.tcl — §34 v4 全链仿真：截停旧 fw → mwr 灌 rom_bmp（模拟 v2 卡合并段）→ rst+dow 新 fw
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set A_ROM [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp.bin"]]
connect
set ok 0
for {set i 0} {$i < 300} {incr i} {
    after 500
    catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
    if {![catch {stop} msg]} { set ok 1; break }
}
if {!$ok} { puts "T: 错误 150s 未放行"; exit 1 }
puts "T: 放行 i=$i，截停旧 fw（尚在 BENCH/LUT 段，无总线野态）"
rst -processor
after 200
puts "T: 灌 rom_bmp 56380 字 @0x8A000000（与 loader 的 rom3@0x8A040000 无交叠）..."
puts "T: mwr: [catch {mwr -force -bin -file $A_ROM 0x8A000000 56380} e] $e"
puts "T: blob 首字 = [lindex [mrd -force 0x8A000000 1] 1]（期望 00400000）"
puts "T: dow v4 elf: [catch {dow $ELF} e] $e"
after 200
puts "T: LMB-after-dow 0x0: [catch {mrd -force 0x0 4} r] $r"
puts "T: TF90: [catch {mrd -force 0x44A00090 1} r] $r"
con
puts "T: con 完成——新 fw TF-wait → blob OK → v2 首帧 → 推理"
exit
