# _mb_diag.tcl — MB 活性解剖：LMB 回读验证 dow 落盘 + 单步看 PC 是否推进/卡死点
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "DIAG: dow..."
dow $ELFM4D
puts "DIAG: LMB[0..7] 回读（应为 elf 指令字）:"
puts "DIAG: [mrd -force 0x00000000 8]"
puts "DIAG: PC after dow: [rrd pc]"
puts "DIAG: 单步 16 拍..."
for {set i 0} {$i < 16} {incr i} {
    catch {stp} e
    puts "DIAG: stp$i pc=[rrd pc] ($e)"
}
puts "DIAG: 连跑 2s 后停:"
con
after 2000
catch {stop}
puts "DIAG: pc=[rrd pc]"
puts "DIAG: SCRATCH04 = [mrd -force 0x8C300000 5]"
exit
