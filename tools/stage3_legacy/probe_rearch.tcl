# probe_rearch.tcl — K325T 在线探测：hw_server 连接 + JTAG 链目标枚举
# 用法：cmd /c 'D:\Xilinx\Vitis\2024.1\bin\xsct.bat probe_rearch.tcl'
puts "PROBE: 连接 hw_server..."
if {[catch {connect} msg]} {
    puts "PROBE: connect 失败: $msg"
    puts "PROBE: 判定=离线（hw_server 不可达）"
    exit 2
}
puts "PROBE: connect OK，枚举 targets..."
set tl [targets]
puts "PROBE: targets 列表:"
puts $tl
if {[string match "*xc7k325t*" $tl]} {
    puts "PROBE: 判定=在线（发现 xc7k325t）"
    targets -set -filter {name =~ "*xc7k325t*"}
    puts "PROBE: 目标已选中: [targets]"
    if {[string match "*MicroBlaze*" $tl]} {
        puts "PROBE: MicroBlaze 核可见（当前 bit 含 MB 或 JTAG 链完整）"
    }
    exit 0
} else {
    puts "PROBE: 判定=离线（JTAG 链上无 xc7k325t——板子未接/未上电/线序问题）"
    exit 1
}
