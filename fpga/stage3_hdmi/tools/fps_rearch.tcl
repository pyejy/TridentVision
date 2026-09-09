# fps_rearch.tcl — REARCH 产线 fps 双采样（10s 窗口）：infer_cnt 差分 → 实测 fps
# SCRATCH[0]=infer_cnt [1]=frame_cnt(相机) [2]=ndet [3]=shown
# 2026-08-05 修订：XSCT mrd 多字读在本环境按行换行输出，lindex 解析会错位；
# 改为逐地址单字读，跨版本稳。
proc rd1 {a} {
    set s [mrd -force $a 1]
    regexp {:\s+([0-9A-Fa-f]{8})} $s -> h
    return $h
}
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
scan [rd1 0x8C300000] %x i0
scan [rd1 0x8C300004] %x f0
set t0 [clock milliseconds]
con
after 10000
catch {stop}
after 200
scan [rd1 0x8C300000] %x i1
scan [rd1 0x8C300004] %x f1
set t1 [clock milliseconds]
set dt [expr {($t1-$t0)/1000.0}]
puts [format "FPSREARCH: infer %d->%d  cam %d->%d  dt=%.1fs  infer_fps=%.3f  cam_fps=%.2f" \
    $i0 $i1 $f0 $f1 $dt [expr {($i1-$i0)/$dt}] [expr {($f1-$f0)/$dt}]]
puts "FPSREARCH: ndet/shown 最近帧 = [rd1 0x8C300008] / [rd1 0x8C30000C]"
puts "FPSREARCH: stage=[rd1 0x8C300010] rdma_fbk=[rd1 0x8C300084]"
con
exit
