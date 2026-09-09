# _diag_bankpix.tcl — 直读 3 个相机 bank 的中部行像素亮度（RGB565→灰度粗估）
# 每 bank 取第 240 行（正中）连续 640 像素 + 第 479 行尾字，dump 成 bin 供 PC 分析
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
set OUT [file normalize [file join [file dirname [info script]] ".." "dumps"]]
for {set b 0} {$b < 3} {incr b} {
    set base [expr {0x8C000000 + $b * 0x100000}]
    set rowaddr [expr {$base + 240 * 640 * 2}]
    mrd -bin -file [file join $OUT "bank${b}_row240.bin"] [format 0x%08X $rowaddr] 320
    puts [format "BANK%d row240 dumped @%08X tail=%s" $b $rowaddr [lindex [mrd -force [format 0x%08X [expr {$base + 614396}]] 1] 1]]
}
puts "BANKPIX_DONE"
exit
