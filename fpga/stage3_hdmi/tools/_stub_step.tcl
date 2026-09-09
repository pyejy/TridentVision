# _stub_step.tcl — 单步桩 30 拍, 逐拍 dump pc/r3/r4/r5/r6
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub_mbrd.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
rst -processor
after 300
dow $STUB
puts "ST: PC0 = [rrd pc]"
for {set i 0} {$i < 30} {incr i} {
    catch {stp} e
    puts "ST: i=$i pc=[rrd pc] r3=[rrd r3] r4=[rrd r4] r5=[rrd r5] r6=[rrd r6] ($e)"
}
con
after 200
exit
