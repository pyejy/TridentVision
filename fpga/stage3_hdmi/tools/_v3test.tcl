# _v3test.tcl — §34 v3 固件自启仿真验证：放行瞬间截停旧 fw → rst+dow 新 fw → con
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
connect
set ok 0
for {set i 0} {$i < 300} {incr i} {
    after 500
    catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
    if {![catch {stop} msg]} { set ok 1; break }
}
if {!$ok} { puts "T: 错误 150s 未放行"; exit 1 }
puts "T: 放行 i=$i，立即截停旧 fw（尚在 BENCH/LUT 段，未触 rom 区，无总线野态）"
rst -processor
after 200
puts "T: dow v3 elf: [catch {dow $ELF} e] $e"
after 200
puts "T: LMB-after-dow 0x0: [catch {mrd -force 0x0 4} r] $r"
puts "T: TF90: [catch {mrd -force 0x44A00090 1} r] $r"
con
puts "T: con 完成——新 fw 应在 TF-wait 中等 loader 完成，随后 v3-diff 路径起跑"
exit
