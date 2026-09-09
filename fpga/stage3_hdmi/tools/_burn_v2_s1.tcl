# v2 烧板段1：烧 bit + 轮询放行 + bypass + TF_STAT 自检
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
puts "S1: bit=[file exists $BIT]"
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "S1: fpga 烧录完成 [clock seconds]"
after 1500
targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
set ok 0
for {set i 0} {$i < 20} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
puts "S1: 轮询结果 ok=$ok i=$i（约 [expr {($i+1)*2}]s）"
if {!$ok} { puts "S1: MB 40s 未放行"; exit 1 }
after 200
mwr -force 0x44A00094 0x2
puts "S1: bypass 写入完成"
set r90 [mrd -force 0x44A00090 1]
puts "S1: TF_STAT(0x90)=$r90"
set r94 [mrd -force 0x44A00094 1]
puts "S1: TF_BOOT(0x94)=$r94"
mwr -force 0x44A00044 0x3
puts "S1: cam_pwr=3 完成 [clock seconds]"
exit
