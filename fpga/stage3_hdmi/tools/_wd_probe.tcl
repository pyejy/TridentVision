# _wd_probe.tcl — ①-B 看门狗硅上验证探针：每 2s 打 {时刻, 0x8C 看门狗, DBG48, S1 帧计数}
# 用法：先启动本探针（后台），再制造流静默（拔线/cam_power off）→ 恢复 → 事后分析自愈时间
fconfigure stdout -buffering line
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "WDPROBE: t(s) WD(0x8C) DBG48 S1_frm"
for {set i 0} {$i < 150} {incr i} {
    catch {
    set wd  [lindex [mrd -force 0x44A0008C 1] 1]
    set dbg [lindex [mrd -force 0x44A00048 1] 1]
    set s1  [lindex [mrd -force 0x8C300004 1] 1]
    puts "WDPROBE: [clock seconds] $wd $dbg $s1"
    } emsg
    if {$emsg ne ""} { puts "WDPROBE: [clock seconds] ERR $emsg" }
    after 2000
}
exit
