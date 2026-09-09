# verify_rearch.tcl — REARCH 产线状态读取：SCRATCH 页 + g_dets dump + RDMA 回退计数
# 用法：xsct verify_rearch.tcl  （先确认 fw 在跑）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
set s [mrd -force 0x8C300000 40]
puts "VERIFY: SCRATCH[0..39] = $s"
#  [0]=infer_cnt [1]=frame_cnt [2]=ndet [3]=shown [4]=stage [5]=总迭代 [8]=tick_acc
#  [9]=jobs段起点tick [21]=snapshot段行数 [22]=jobs段行数 [24]=帧周期行数 [30]=attn重试 [31]=crop拍 [33]=RDMA回退
puts "VERIFY: RDMA_GO = [mrd -force 0x44A0010C 1]（bit1 err 应 0）"
# g_dets dump：ndet(1字) + 300×24B @0x88000000（.ddrbss 契约，新 elf 已核符号不变）
mrd -force -bin -file [file join $ROOT "dumps" "rearch_gdets.bin"] 0x88000000 7204
puts "VERIFY: g_dets dumped -> dumps/rearch_gdets.bin"
con
exit
