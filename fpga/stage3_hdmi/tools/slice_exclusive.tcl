# slice_exclusive.tcl — 测量各裁剪集合的独占/共享 SLICE（只读分析）
open_checkpoint vivado/tv3h.runs/impl_rrC/stage3_hdmi_top_routed.dcp
set out [open util_a200t_eval/slice_exclusive.txt w]
proc mkset {hierlist} {
    set cl {}
    foreach h $hierlist {
        set cl [concat $cl [get_cells -quiet [list $h]] [get_cells -quiet -hierarchical -filter "NAME =~ $h/*"]]
    }
    return $cl
}
proc excl_count {cl tag out} {
    array set inset {}
    foreach c $cl { set inset($c) 1 }
    set st [get_sites -quiet -of_objects $cl]
    set sl [lsort -unique [lsearch -all -inline -glob $st "SLICE*"]]
    set ex 0; set sh 0
    foreach s $sl {
        set sc [get_cells -quiet -of_objects [get_sites $s]]
        set allin 1
        foreach c $sc { if {![info exists inset($c)]} { set allin 0; break } }
        if {$allin} {incr ex} else {incr sh}
    }
    puts $out "$tag cells=[llength $cl] slices_total=[llength $sl] exclusive=$ex shared=$sh"
    unset inset
}
set GIGE [mkset {u_udp_rx_top u_gvsp_parser u_gvsp_to_ddr_adapter u_gvsp_wd u_axi_master_write_g2d \
                 bd_i/tv3h_bd_i/axi_interconnect_0/s03_couplers bd_i/tv3h_bd_i/axi_interconnect_0/s03_mmu}]
excl_count $GIGE GIGE_PLUS_S03 $out
set DBG [mkset {u_snap_pp bd_i/tv3h_bd_i/axi_interconnect_0/s06_couplers bd_i/tv3h_bd_i/axi_interconnect_0/s06_mmu}]
excl_count $DBG SNAP_PLUS_S06 $out
close $out
puts "SLICE_EXCL_DONE"
exit
