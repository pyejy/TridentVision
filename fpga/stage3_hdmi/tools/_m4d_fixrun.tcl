# _m4d_fixrun.tcl — M4D 134点回归·运行段（2026-07-29 修正版）
# 修正：dow 当前构建 tv3h_fw.elf（07-28，job 表 rom_off=21720/44261 与现行 blob 匹配），
#   弃用 07-24 陈旧 tv3h_fw_m4d.elf（其 jid58 rom_off=0x22800 指向 blob 外 → attn_rom 读
#   垃圾 0x0000FFFF → 引擎 AT_LD 无限循环，本轮根因）。零 rst 流（禁 rst -processor/-system）。
# 前置：sys50 bit 已烧、TF loader done（weights+rom_bmp3 已载）、blob 区幸存或补灌。
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set INBIN [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
set ROMBIN [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp.bin"]]
puts "FIX: elf=[file exists $ELF] input=[file exists $INBIN] rom=[file exists $ROMBIN]"

connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300

# 0) blob 区首检：hdr@21720 必须 0x00090000，否则补灌（56380 字）
set hdr [lindex [mrd -force 0x8A015360 1] 1]
puts "FIX: blob hdr@21720 = $hdr （exp 00090000）"
if {![string match -nocase "*00090000" $hdr]} {
    puts "FIX: blob 区受损，补灌 56380 字..."
    mwr -force -bin -file $ROMBIN 0x8A000000 56380
    puts "FIX: 补灌后 hdr = [lindex [mrd -force 0x8A015360 1] 1]"
}
# 附查 jid108 hdr@44261 (0x8A02B394)
puts "FIX: blob hdr@44261 = [lindex [mrd -force 0x8A02B394 1] 1] （exp 00090000）"

# 1) 灌静态输入
puts "FIX: 灌静态输入区（73728 字 @0x80000000）..."
mwr -force -bin -file $INBIN 0x80000000 73728

# 2) 零 rst dow 当前 fw
mwr -force 0x44A00004 0x0
puts "FIX: dow tv3h_fw.elf（零 rst）..."
dow $ELF
puts "FIX: PC0 = [rrd pc]"
con

# 3) 轮询 SCRATCH[4]，最多 90s（引擎 ~3s/帧，首帧含全量 ROM 装载）
puts "FIX: 运行中（9x10s 轮询）..."
for {set s 0} {$s < 9} {incr s} {
    after 10000
    catch {stop}
    after 150
    set s4 [lindex [mrd -force 0x8C300010 1] 1]
    set pc [rrd pc]
    puts "FIX: t=[expr {($s+1)*10}]s SCRATCH[4]=$s4 PC=$pc"
    con
    after 150
}

catch {stop}
after 300
puts "FIX: 终态 PC = [rrd pc]"
puts "FIX: STATUS = [mrd -force 0x44A00000 1]"
puts "FIX: ENG 0x54 = [mrd -force 0x44A00054 1]"
puts "FIX: ENG 0x58 = [mrd -force 0x44A00058 1]"
puts "FIX: SCRATCH[4]  = [mrd -force 0x8C300010 1]"
puts "FIX: SCRATCH[30] = [mrd -force 0x8C300078 1]"
puts "FIX: SCRATCH[33] = [mrd -force 0x8C300084 1]"
for {set i 0} {$i < 9} {incr i} {
    set a [format "0x%08X" [expr 0x44A0005C + 4*$i]]
    puts "FIX: ATTN[$i] = [lindex [mrd -force $a 1] 1]"
}
con
after 200
puts "FIX: 运行段完成（目标保持运行，转 dump 段）"
exit
