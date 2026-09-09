# lic_stub_trace.tcl — 桩指令级单步追踪：看 stub 是否逐条执行
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300
mwr -force 0x00007800 0x0
dow "tools/_licstub_bad.elf"
puts "TRC_PC0=[rrd pc]"
for {set i 1} {$i <= 10} {incr i} {
    catch {stp} e
    if {$e ne ""} { puts "TRC_STP$i=ERR: $e"; break }
    puts "TRC_STP$i pc=[lindex [rrd pc] end] r4=[lindex [rrd r4] end] r5=[lindex [rrd r5] end] r6=[lindex [rrd r6] end]"
}
puts "TRC_MARKS=[mrd -force 0x00007800 2]"
exit
