# lic_stp_norst.tcl — E1: 不 rst，dow + rwr pc 0 + stp 看真实执行
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300
dow "tools/_licstub_bad.elf"
catch {rwr pc 0x0} e
if {$e ne ""} { puts "E1_RWRPC=ERR: $e" }
puts "E1_PC_SET=[lindex [rrd pc] end]"
for {set i 1} {$i <= 4} {incr i} {
    catch {stp} e
    if {$e ne ""} { puts "E1_STP$i=ERR: [lindex [split $e \n] 0]"; break }
    puts "E1_STP$i pc=[lindex [rrd pc] end] r4=[lindex [rrd r4] end] r6=[lindex [rrd r6] end]"
}
puts "E1_MARK=[mrd -force 0x00007800 1]"
exit
