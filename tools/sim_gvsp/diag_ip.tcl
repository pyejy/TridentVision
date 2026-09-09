set proj "C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/TridentVision/TridentVision.xpr"
open_project $proj
puts "ALL_IPS: [get_ips]"
foreach ip [get_ips] {
    puts "IP=$ip LOCKED=[get_property IS_LOCKED $ip] SYNTH_CP=[get_property GENERATE_SYNTH_CHECKPOINT $ip]"
}
puts "CLKWIZ_XCI_FILES: [get_files -quiet clk_wiz.xci]"
puts "CLKWIZ_FS: [get_filesets -quiet clk_wiz]"
set fs [get_filesets -quiet clk_wiz]
if {$fs ne ""} {
    puts "FS_FILES: [get_files -of $fs]"
}
puts "ALL_XCI: [get_files -quiet *.xci]"
close_project
puts "DIAG_DONE"
