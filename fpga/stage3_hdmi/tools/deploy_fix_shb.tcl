# deploy_fix_shb.tcl — 部署 shB 修复版固件并捕获首周期 dets（不重烧 bit、不重灌 DDR）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
set ELF  [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set OUT  [file join $ROOT "dumps"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
rst -processor
after 200
dow $ELF
puts "FIX: dow 完成，con"
con

proc scratch {a} { set s [mrd -force $a 1]; scan [lindex $s 1] %x v; return $v }
# 等首周期 postprocess 完成（infer>=1 且 stage 离开 25x 回到 jobs，或 ndet 已写）
set t0 [clock seconds]
puts "FIX: 等首周期推理完成..."
while {1} {
    after 3000
    set ni [scratch 0x8C300000]; set st [scratch 0x8C300010]
    if {$ni >= 2} break            ;# 第 2 周期开始 = 首周期 dets 已定稿且 stage 回 jobs
    if {[clock seconds] - $t0 > 240} { puts "FIX: 超时 ni=$ni st=$st"; exit 1 }
}
puts "FIX: infer=$ni stage=$st，dump 修复后 g_dets..."
mrd -bin -file [file join $OUT "fix_gdets.bin"] 0x88000000 1801
puts "FIX: SCRATCH = [mrd -force 0x8C300000 4]"
puts "FIX: 完成"
exit
