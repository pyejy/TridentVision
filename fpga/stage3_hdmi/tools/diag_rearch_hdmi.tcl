# diag_rearch_hdmi.tcl — REARCH 产线 snap_pp 配置读回 + CLS/BOX 头内容抽查
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "DIAG: snap_pp cfg 0x44A28000..1C:"
puts [mrd -force 0x44A28000 8]
puts "DIAG: 期望 CLS_BASE 字节 = 821AC340 / 821B7BC0 / 821BA9E0（@0x44A28010/14/18）"
# CLS 头各 dump 32 字（i16 logit 对）
foreach {nm a} {cls0 0x821AC340 cls1 0x821B7BC0 cls2 0x821BA9E0 box0 0x82199140} {
    puts "DIAG: $nm @$a:"
    puts [mrd -force $a 8]
}
con
exit
