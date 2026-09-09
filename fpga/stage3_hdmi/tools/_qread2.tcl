# _qread2.tcl — 扩展快读：SCR0/4/5/7/30/33 + PC + R_CTRL + RDMA
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
proc rd1 {a} {
    if {[catch {mrd -force $a 1} r]} { return "ERR" }
    scan [lindex $r 1] "%x" v
    return [format "0x%08x" $v]
}
catch {stop}
after 150
puts "Q2 PC: [catch {rrd pc} p] $p"
puts "Q2 SCR0(infer): [rd1 0x8C300000]"
puts "Q2 SCR4(jid): [rd1 0x8C300010]"
puts "Q2 SCR7(flags): [rd1 0x8C30001C]"
puts "Q2 SCR30(attn_retry): [rd1 0x8C300078]"
puts "Q2 SCR33(dma_fallback): [rd1 0x8C300084]"
puts "Q2 R_CTRL: [rd1 0x44A00000]"
puts "Q2 RDMA_GO: [rd1 0x44A0010C]"
puts "Q2 TF90: [rd1 0x44A00090]"
con
puts "Q2 done"
exit
