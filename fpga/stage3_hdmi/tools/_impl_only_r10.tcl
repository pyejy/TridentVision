open_project vivado/tv3h.xpr
reset_run impl_1
launch_runs impl_1 -jobs 8
wait_on_run impl_1
set s [get_property STATUS [get_runs impl_1]]
puts "IMPL_ONLY_STATUS: $s"
if {[string match "*write_bitstream Complete*" $s]} {
    puts "ACCEL_STAGE3_BIT: ./vivado/tv3h.runs/impl_1/stage3_hdmi_top.bit"
}
exit
