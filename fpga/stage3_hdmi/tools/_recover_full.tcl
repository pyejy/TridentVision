# 全链路恢复：fpga -f 清野 → 盲等 loader done → bypass → dow → con → 判活
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RECOV: fpga 重烧完成 [clock seconds]（loader 自启，盲等 done）"
after 1500
targets -set -filter {name =~ "*MicroBlaze #*"}
set ok 0
for {set i 0} {$i < 90} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
puts "RECOV: 轮询 ok=$ok（约 [expr {($i+1)*2}]s）[clock seconds]"
if {!$ok} { puts "RECOV: 180s 未放行"; exit 1 }
after 200
set ts [mrd -force 0x44A00090 1]
puts "RECOV: TF_STAT=$ts"
scan [lindex $ts 1] "%x" v
puts [format "RECOV: done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d" [expr {($v>>31)&1}] [expr {($v>>30)&1}] [expr {($v>>26)&15}] [expr {($v>>22)&15}] [expr {($v>>18)&15}] [expr {$v&0x3FFFF}]]
mwr -force 0x44A00094 0x2
puts "RECOV: bypass=1"
dow "../fw/build/tv3h_fw.elf"
puts "RECOV: dow ok"
con
after 2500
catch {stop}
puts "RECOV: SCRATCH=[mrd -force 0x8C300000 4]"
con
puts "RECOV: done [clock seconds]"
exit
