# TF 加载（相机关电去 MIG 并发）：cam_pwr off → 重烧 bit → 盲等放行 → TF_STAT → cam_pwr on
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x44A00044 0x1
puts "TFLOAD: cam_pwr OFF（相机关电，G2D 停帧，MIG 独占给 loader）"
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "TFLOAD: fpga 重烧完成 [clock seconds]（loader 无并发加载开始）"
after 1500
targets -set -filter {name =~ "*MicroBlaze #*"}
set ok 0
for {set i 0} {$i < 45} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
puts "TFLOAD: 轮询 ok=$ok（约 [expr {($i+1)*2}]s）[clock seconds]"
if {!$ok} { puts "TFLOAD: 90s 未放行"; exit 1 }
after 200
set ts [mrd -force 0x44A00090 1]
puts "TFLOAD: TF_STAT=$ts"
scan [lindex $ts 1] "%x" v
puts [format "TFLOAD: done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d" [expr {($v>>31)&1}] [expr {($v>>30)&1}] [expr {($v>>26)&15}] [expr {($v>>22)&15}] [expr {($v>>18)&15}] [expr {$v&0x3FFFF}]]
mwr -force 0x44A00044 0x3
puts "TFLOAD: cam_pwr ON（相机复电）"
exit
