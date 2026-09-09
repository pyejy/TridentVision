# axil_anatomy3.tcl — u_axil 内 CARRY4 与 FSM 细胞名单（只读分析）
open_checkpoint vivado/tv3h.runs/impl_rrC/stage3_hdmi_top_routed.dcp
set out [open util_a200t_eval/axil_anatomy3.txt w]
set cl [get_cells -quiet -hierarchical -filter {NAME =~ u_axil/* && REF_NAME == CARRY4}]
puts $out "CARRY4 count = [llength $cl]"
foreach c [lsort $cl] { puts $out [get_property NAME $c] }
puts $out "--- sequential FSM cells ---"
set f [lsearch -all -inline -glob [get_cells -quiet -hierarchical -filter {NAME =~ u_axil/*}] "*sequential*"]
puts $out "sequential count = [llength $f]"
close $out
puts "AXIL_ANATOMY3_DONE"
exit
