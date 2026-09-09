# enum_viol.tcl — 枚举 impl_rrA 全部 setup 违规端点（摘要式），供分类统计
open_project [file join vivado tv3h.xpr]
open_run impl_rrA
report_timing -max_paths 400 -nworst 1 -path_type summary -slack_lesser_than 0 -sort_by slack -file reports/rrA_viol_summary.rpt
puts "ENUM_VIOL_DONE"
exit 0
