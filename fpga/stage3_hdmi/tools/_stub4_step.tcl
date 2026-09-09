# _stub4_step.tcl — 单步纯写桩, 每拍全寄存器 dump
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set STUB  [file join $ROOT "tools" "_stub4.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x44A00004 0x0
dow $STUB
puts "SS: PC0 = [rrd pc]"
puts "SS: REGS0: [rrd]"
for {set i 0} {$i < 10} {incr i} {
    catch {stp} e
    puts "SS: i=$i pc=[lindex [rrd pc] 1] ($e)"
    puts "SS: r4=[lindex [rrd r4] 1] r6=[lindex [rrd r6] 1] r7=[lindex [rrd r7] 1] r8=[lindex [rrd r8] 1]"
}
puts "SS: CFG0 = [mrd -force 0x44A00004 1]"
puts "SS: LMB7800 = [mrd -force 0x00007800 1]"
con
after 200
exit
