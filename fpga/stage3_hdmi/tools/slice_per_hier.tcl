# slice_per_hier.tcl — 精确统计各层次占用 SLICE 数（只读分析；SITE 唯一化）
open_checkpoint vivado/tv3h.runs/impl_rrC/stage3_hdmi_top_routed.dcp
set out [open util_a200t_eval/slice_per_hier.txt w]
proc hier_slices {h} {
    set cl [get_cells -quiet [list $h]]
    set cl [concat $cl [get_cells -quiet -hierarchical -filter "NAME =~ $h/*"]]
    set st [get_sites -quiet -of_objects $cl]
    set sl [lsort -unique [lsearch -all -inline -glob $st "SLICE*"]]
    return [list [llength $cl] [llength $sl]]
}
foreach h {u_udp_rx_top u_gvsp_parser u_gvsp_to_ddr_adapter u_gvsp_wd u_axi_master_write_g2d \
           u_axil u_axim u_eng u_romdma u_snap_pp u_tfload u_topk_pp u_pool_feed \
           u_hdmi_display u_frame_reader u_fifo_line_buffer u_axi_master_read bd_i} {
    lassign [hier_slices $h] nc ns
    puts $out "$h cells=$nc slices=$ns"
}
# GigE 栈合并口径（5 实例去重）
set gcl {}
foreach h {u_udp_rx_top u_gvsp_parser u_gvsp_to_ddr_adapter u_gvsp_wd u_axi_master_write_g2d} {
    set gcl [concat $gcl [get_cells -quiet [list $h]] [get_cells -quiet -hierarchical -filter "NAME =~ $h/*"]]
}
set gst [get_sites -quiet -of_objects $gcl]
puts $out "GIGE_TOTAL cells=[llength $gcl] slices=[llength [lsort -unique [lsearch -all -inline -glob $gst "SLICE*"]]]"
# interconnect 各 coupler/mmu 口（找 G2D/SNAP 对应口）
foreach c [get_cells -quiet -hierarchical -filter {NAME =~ *coupler* || NAME =~ *mmu*}] {
    set cst [get_sites -quiet -of_objects [get_cells -quiet -hierarchical -filter "NAME =~ $c/*"]]
    puts $out "BDPORT $c slices=[llength [lsort -unique [lsearch -all -inline -glob $cst "SLICE*"]]]"
}
close $out
puts "SLICE_HIER_DONE"
exit
