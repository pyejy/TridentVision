# axil_anatomy.tcl — 解剖 u_axil 的 12959 LUT 构成（只读分析）
open_checkpoint vivado/tv3h.runs/impl_rrC/stage3_hdmi_top_routed.dcp
set out [open util_a200t_eval/axil_anatomy.txt w]
set cl [get_cells -quiet -hierarchical -filter {NAME =~ u_axil/*}]
puts $out "u_axil cell count = [llength $cl]"
# REF_NAME 直方图
array set refh {}
foreach c $cl { incr refh([get_property REF_NAME $c]) }
puts $out "--- REF_NAME histogram ---"
foreach k [lsort -decreasing -dictionary -command {apply {{a b} {return 0}}} [array names refh]] {}
foreach {k v} [lsort -stride 2 -decreasing -integer -index 1 [array get refh]] { puts $out "$k $v" }
# 名字前缀直方图（看归属逻辑）
array set ph {}
foreach c $cl {
    set n [string range [get_property NAME $c] 7 46]
    incr ph($n)
}
puts $out "--- top name prefixes (count>=8) ---"
foreach {k v} [lsort -stride 2 -decreasing -integer -index 1 [array get ph]] {
    if {$v >= 8} { puts $out "$v $k" }
}
close $out
puts "AXIL_ANATOMY_DONE"
exit
