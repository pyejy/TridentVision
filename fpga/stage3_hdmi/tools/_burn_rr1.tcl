# _burn_rr1.tcl — 烧 impl_rr1（拥塞重掷版 v3, FIFO64 err7 修复）+ TF 自举加载计时
# 流程：cam_pwr off → fpga -f(impl_rr1) → 盲等放行（MB 被 loader 扣复位期间 stop/mrd 全拒）
#   → 放行后读 TF_STAT 解码 → cam_pwr on
# 输出关键量：t_burn（fpga 完成时刻）、t_rel（放行时刻）、load_sec=t_rel-t_burn、
#   done/err/ecode/state/retry/prog_sec
# 用法：xsct.bat _burn_rr1.tcl   （失败路径也会读 TF_STAT 诊断，exit 码区分）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_rr1" "stage3_hdmi_top.bit"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
mwr -force 0x44A00044 0x2
puts "BURN: cam_pwr OFF（写2, pin=1；G2D 停帧 MIG 让给 loader）"
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
set t_burn [clock seconds]
puts "BURN: fpga 重烧完成 t_burn=$t_burn"
after 1500
set ok 0
set t_rel $t_burn
for {set i 0} {$i < 60} {incr i} {
    after 2000
    if {![catch {targets -set -filter {name =~ "*MicroBlaze #*"}} msg0] && ![catch {stop} msg]} {
        set ok 1
        set t_rel [clock seconds]
        break
    }
}
puts "BURN: 放行 ok=$ok 等待约 [expr {($i+1)*2}]s t_rel=$t_rel"
set load_sec [expr {$t_rel - $t_burn}]
puts "BURN: load_sec(粗,含1.5s底+轮询粒度2s)=$load_sec"
if {!$ok} {
    # 未放行也尝试读 TF_STAT 拿 err_code（MB 扣死时 mrd 可能全拒, catch 兜底）
    catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
    if {![catch {stop} m2]} { after 200 }
    if {![catch {mrd -force 0x44A00090 1} ts]} {
        scan [lindex $ts 1] "%x" v
        puts [format "BURN: TF_STAT done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d" [expr {($v>>31)&1}] [expr {($v>>30)&1}] [expr {($v>>26)&15}] [expr {($v>>22)&15}] [expr {($v>>18)&15}] [expr {$v&0x3FFFF}]]
    } else {
        puts "BURN: TF_STAT 读失败（MB 仍扣死）"
    }
    puts "BURN: FAIL_PATH"
    exit 1
}
after 200
set ts [mrd -force 0x44A00090 1]
scan [lindex $ts 1] "%x" v
puts [format "BURN: TF_STAT done=%d err=%d ecode=%d state=%d retry=%d prog_sec=%d" [expr {($v>>31)&1}] [expr {($v>>30)&1}] [expr {($v>>26)&15}] [expr {($v>>22)&15}] [expr {($v>>18)&15}] [expr {$v&0x3FFFF}]]
mwr -force 0x44A00044 0x3
puts "BURN: cam_pwr ON（写3, pin=0）"
# ---- 七抽点（TF 加载两区即时校验） ----
puts "BURN: CKPT WT@0x0 exp=00295325 act=[mrd -force 0x80080000 1]"
puts "BURN: CKPT WT@0x400000 exp=EEE7F5F2 act=[mrd -force 0x80480000 1]"
puts "BURN: CKPT WT@0x1000000 exp=10E7F1F0 act=[mrd -force 0x81080000 1]"
puts "BURN: CKPT WT@0x1EADFFC exp=F9E90200 act=[mrd -force 0x81F2DFFC 1]"
puts "BURN: CKPT ROM3@0x0 exp=0000008B act=[mrd -force 0x8A040000 1]"
puts "BURN: CKPT ROM3@0x23F20 exp=02F8D775 act=[mrd -force 0x8A063F20 1]"
puts "BURN: CKPT ROM3@0x47E40 exp=00000300 act=[mrd -force 0x8A087E40 1]"
puts "BURN: PASS_PATH load_sec=$load_sec（注意：rom_bmp@0x8A000000 不在 TF 镜像, 需 JTAG 补灌后 fw 才可跑）"
exit
