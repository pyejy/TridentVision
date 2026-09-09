# burn_only_m5b.tcl — M5b 显示切换版快速烧板：烧 bit + halt MB
# （显示通路纯 RTL，无需 31MB 预灌/固件；LMB 被重配置清空，MB 必须 halt 防跑飞）
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat burn_only_m5b.tcl'
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]

puts "BURN: bit=[file exists $BIT]"
connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "BURN: fpga 烧录完成"
after 2000

targets -set -filter {name =~ "*MicroBlaze #*"}
rst -system
after 1000
catch {stop}
after 200
set st [state]
puts "BURN: MB state = $st"
if {![string match -nocase "*stopped*" $st]} {
    catch {stop}
    after 200
    puts "BURN: MB state(2) = [state]"
}
puts "BURN: 完成（无预灌；相机需断电重启后由硬件 GVCP 重新初始化）"
exit
