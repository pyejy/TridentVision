# _pinpoint.tcl — 定位 fw 卡死点：PC×6 + R_CTRL + 关键状态字
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc rd1 {a} {
    if {[catch {mrd -force $a 1} r]} { return "ERR" }
    scan [lindex $r 1] "%x" v
    return [format "0x%08x" $v]
}
catch {stop}
after 150
for {set i 1} {$i <= 6} {incr i} {
    puts "PIN PC$i: [catch {rrd pc} p] $p"
    con
    after 200
    catch {stop}
    after 100
}
puts "PIN R_CTRL: [rd1 0x44A00000]"
puts "PIN RDMA_GO: [rd1 0x44A0010C]"
puts "PIN SCR0(infer): [rd1 0x8C300000]"
puts "PIN SCR4(jid): [rd1 0x8C300010]"
puts "PIN SCR7(flags): [rd1 0x8C30001C]"
puts "PIN SCR30(attn_retry): [rd1 0x8C300078]"
puts "PIN crop_active: [rd1 0x0000E764]"
puts "PIN s_pp_pending: [rd1 0x0000C630]"
puts "PIN latest_bank: [rd1 0x0000E778]"
puts "PIN DBG48: [rd1 0x44A00048]"
con
puts "PIN done"
exit
