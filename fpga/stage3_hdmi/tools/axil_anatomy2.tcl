# axil_anatomy2.tcl — u_axil 细胞按关键词归桶（只读分析）
open_checkpoint vivado/tv3h.runs/impl_rrC/stage3_hdmi_top_routed.dcp
set out [open util_a200t_eval/axil_anatomy2.txt w]
set cl [get_cells -quiet -hierarchical -filter {NAME =~ u_axil/*}]
puts $out "total cells = [llength $cl]"
set buckets {RDATA attn attn_rom job JOB loop mac MAC cyc lost dbg guard wd_status tf_ cam mult cfg_ START rvalid bvalid araddr rom_addr sticky pol pwr}
foreach b $buckets {
    set hit [lsearch -all -inline -glob $cl "*${b}*"]
    puts $out "bucket $b = [llength $hit]"
}
puts $out "--- 60 sample names ---"
set n 0
foreach c [lsort $cl] {
    puts $out [get_property NAME $c]
    incr n
    if {$n >= 60} break
}
close $out
puts "AXIL_ANATOMY2_DONE"
exit
