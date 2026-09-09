# _m4d_bis47.tcl — H1 并发腐败检验：SCRATCH[7]=0x47（关 crop CDMA/pp_finish/裸等待环）
# 若 FFFF 消失 → 根因 = 并发 DMA 流量污染 MB blob 读；若依旧 → fw 执行上下文问题。
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set INBIN [file normalize [file join $ROOT ".." "stage3" "assets" "mem_input.bin"]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "B47: blob hdr@21720 = [lindex [mrd -force 0x8A015360 1] 1]（exp 00090000）"
puts "B47: 灌静态输入..."
mwr -force -bin -file $INBIN 0x80000000 73728
mwr -force 0x44A00004 0x0
mwr -force 0x8C300078 0x0
mwr -force 0x8C300084 0x0
puts "B47: dow tv3h_fw.elf（零 rst）..."
dow $ELF
puts "B47: PC0 = [rrd pc]"
# 关键：bisect 位在 con 前落（fw 从不写 SCRATCH[7]）
mwr -force 0x8C30001C 0x47
puts "B47: SCRATCH[7] = [lindex [mrd -force 0x8C30001C 1] 1]（exp 00000047）"
con
puts "B47: 运行中（8x10s 轮询）..."
for {set s 0} {$s < 8} {incr s} {
    after 10000
    catch {stop}
    after 150
    set s4 [lindex [mrd -force 0x8C300010 1] 1]
    set pc [rrd pc]
    puts "B47: t=[expr {($s+1)*10}]s SCRATCH[4]=$s4 PC=$pc"
    con
    after 150
}
catch {stop}
after 300
puts "B47: 终态 PC = [rrd pc]"
puts "B47: ENG 0x54 = [mrd -force 0x44A00054 1]"
puts "B47: ENG 0x58 = [mrd -force 0x44A00058 1]"
puts "B47: SCRATCH[4]  = [mrd -force 0x8C300010 1]"
puts "B47: SCRATCH[7]  = [mrd -force 0x8C30001C 1]"
puts "B47: SCRATCH[30] = [mrd -force 0x8C300078 1]"
puts "B47: SCRATCH[33] = [mrd -force 0x8C300084 1]"
for {set i 0} {$i < 9} {incr i} {
    set a [format "0x%08X" [expr 0x44A0005C + 4*$i]]
    puts "B47: ATTN[$i] = [lindex [mrd -force $a 1] 1]"
}
con
after 200
puts "B47: 运行段完成"
exit
