# TF 加载超时打破：重烧同 bit 重启 tf_loader，盲等放行后读诊断
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RELOAD: fpga 重烧完成 [clock seconds]（tf_loader 重新自启）"
after 1500
targets -set -filter {name =~ "*MicroBlaze #*"}
set ok 0
for {set i 0} {$i < 60} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
puts "RELOAD: 轮询 ok=$ok i=$i（约 [expr {($i+1)*2}]s）[clock seconds]"
if {!$ok} { puts "RELOAD: 120s 未放行（loader 再次卡死）"; exit 1 }
after 200
puts "RELOAD: TF_STAT=[mrd -force 0x44A00090 1]"
puts "RELOAD: WT0=[mrd -force 0x80080000 1]"
exit
