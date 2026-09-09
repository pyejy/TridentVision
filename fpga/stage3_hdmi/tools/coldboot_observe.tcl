# coldboot_observe.tcl — REARCH-v1 冷启动计时观测
# 只读观测：每秒 stop→读→con（同 fps_rearch.tcl 读法），不干预启动流程。
# 用法：板子断电状态下启动本脚本（或上电后立即启动），计时起点≈上电。
# 记录：TF_STAT@0x44A00090、SCRATCH[0]=推理计数@0x8C300000、[2]=ndet、[3]=shown
# 退出：SCRATCH[0] >= 30（连续推理确认出图）或 120 次超时。
proc rd1 {a} {
    set s [mrd -force $a 1]
    regexp {:\s+([0-9A-Fa-f]{8})} $s -> h
    return $h
}
catch {connect}
set t0 [clock seconds]
puts "COLDBOOT: t0=[clock format $t0 -format %H:%M:%S] 开始轮询（板子可在此刻上电）"
flush stdout
for {set i 0} {$i < 120} {incr i} {
    catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
    set el [expr {[clock seconds] - $t0}]
    set tf "NA"; set s0 "NA"; set s2 "NA"; set s3 "NA"
    if {[catch {stop}] == 0} {
        after 150
        catch {set tf [rd1 0x44A00090]}
        catch {set s0 [rd1 0x8C300000]}
        catch {set s2 [rd1 0x8C300008]}
        catch {set s3 [rd1 0x8C30000C]}
        catch {con}
    }
    puts "T+${el}s TF_STAT=$tf INFER=$s0 NDET=$s2 SHOWN=$s3"
    flush stdout
    if {$s0 ne "NA"} {
        set v 0
        if {[catch {scan $s0 %x v}] == 0 && $v >= 30} {
            puts "COLDBOOT: T+${el}s 推理计数达 $s0，自主出图确认"
            break
        }
    }
    after 1000
}
set w0 "NA"; set rle "NA"
catch {targets -set -filter {name =~ "*MicroBlaze #*"}}
if {[catch {stop}] == 0} {
    after 150
    catch {set w0 [rd1 0x80080000]}
    catch {set rle [rd1 0x8A300000]}
    catch {con}
}
puts "FINAL: 权重首字=$w0 RLE首字=$rle  (v3 卡期望: 权重=00fbcfee, RLE=00000055；V1.0 卡权重=00295325)"
exit
