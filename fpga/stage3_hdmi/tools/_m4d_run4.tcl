# _m4d_run4.tcl — 等 loader 放行→立即 stop 保持→dow M4D→con→活性验证
# 背景：rst -system 重启 loader，done 前 MB 扣复位 dow 挂死；须等放行后立即停住（防垃圾乱跑）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
connect
set ok 0
for {set i 0} {$i < 60} {incr i} {
    after 2000
    if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}} m0] && ![catch {stop} m1]} {
        set ok 1
        break
    }
}
puts "M4D4: 放行 ok=$ok (i=$i, 约 [expr {($i+1)*2}]s)"
if {!$ok} { puts "M4D4: 120s 未放行，退出"; exit 1 }
after 200
puts "M4D4: TF_STAT = [mrd -force 0x44A00090 1]"
puts "M4D4: dow..."
dow $ELFM4D
puts "M4D4: con"
con
after 4000
catch {stop}
puts "M4D4: SCRATCH08(4s) = [mrd -force 0x8C300000 8]"
puts "M4D4: RCTRL = [mrd -force 0x44A00000 1]"
con
puts "M4D4: done"
exit
