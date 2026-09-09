# _v5boot.tcl — §34 v5 flash 自启验证：不 dow，让 flash 原生 v5 跑
# 流程：截停(flash fw 在 TF-wait) → LMB 特征字校验 v5 → mwr 灌 rom_bmp(模拟 v2 卡) → rst+con
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set A_ROM [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp.bin"]]
connect
set ok 0
for {set i 0} {$i < 300} {incr i} {
    after 500
    catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
    if {![catch {stop} msg]} { set ok 1; break }
}
if {!$ok} { puts "V5B: 错误 150s 未放行"; exit 1 }
puts "V5B: 截停 flash fw i=$i"
# v5 特征字：0x8=B0000000（旧版=金标 B80835D8）；头四词期望 B0000000 B8080020 B0000000 B80835D8
puts "V5B: LMB 0x0..0xC: [mrd -force 0x0 4]"
puts "V5B: TF_STAT(loader): [mrd -force 0x44A00090 1]"
puts "V5B: mwr rom_bmp: [catch {mwr -force -bin -file $A_ROM 0x8A000000 56380} e] $e"
puts "V5B: blob 首字 = [lindex [mrd -force 0x8A000000 1] 1]（期望 00400000）"
rst -processor
after 200
con
puts "V5B: con 完成——flash v5 fw 原生重跑：TF-wait 秒过 → blob OK → 推理"
exit
