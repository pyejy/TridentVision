# _pf_cyc.tcl - R9 引擎周期实测：dump JOB_TOT 表（0x8C300600，139 job × 4B）求和
# cyc_tot 拍数频率无关（纯 RTL 工作计数）；P6 @50MHz 基线 Σ=21.63M clk=432ms
# 60MHz 预期：Σ≈21.63M clk → 墙钟 361ms（帧周期轨迹 600→? 见终报）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set raw [mrd -force 0x8C300600 139]
set sum 0
set cnt 0
foreach item $raw {
    foreach w [split $item " \t\n:"] {
        if {[regexp {^[0-9A-Fa-f]{1,8}$} $w] && [string length $w] <= 8} {
            # 跳过地址词（含 A-F 大写段是地址 8C3006xx，值也可能含 A-F；靠长度与位置不可分——改取每 item 最后一词）
        }
    }
    set w [lindex [split $item " \t\n:"] end]
    if {$w ne "" && [regexp {^[0-9A-Fa-f]+$} $w]} {
        scan $w %x x
        set sum [expr {$sum + $x}]
        incr cnt
    }
}
puts "PF_CYC n=$cnt sum_clk=$sum ms_at_60mhz=[expr {$sum/60000.0}] ms_at_50mhz=[expr {$sum/50000.0}]"
exit
