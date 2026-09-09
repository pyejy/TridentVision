open_project vivado/tv3h.xpr
open_run impl_1
puts "RUN_OPENED"
write_bitstream -force ./vivado/tv3h.runs/impl_1/stage3_hdmi_top.bit
puts "RESUME_BIT_DONE"
catch {report_timing_summary -file reports/hdmi_timing_impl.rpt}
catch {report_utilization -file reports/hdmi_utilization_impl.rpt}
puts "RESUME_R10_DONE"
exit
