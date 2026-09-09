open_project [file normalize [file join [file dirname [info script]] ".." "vivado" "TridentVision_stage3.xpr"]]
open_bd_design [get_files *.bd]
foreach obj {axi_smc/S00_AXI axi_smc/M01_AXI axi_smc/M02_AXI axi_smc/S01_AXI microblaze_0/M_AXI_DP} {
    set p [get_bd_intf_pins $obj]
    if {[catch {set_property CONFIG.CLK_DOMAIN stage3_bd_clk_wiz_0_0_clk_out3 $p} msg]} {
        puts "CLKFIX: $obj 不可写: $msg"
    } else {
        puts "CLKFIX: $obj 可写, 读后=[get_property CONFIG.CLK_DOMAIN $p]"
    }
}
foreach obj {S_AXI_ENGINE M_AXI_CFG} {
    set p [get_bd_intf_ports $obj]
    if {[catch {set_property CONFIG.CLK_DOMAIN stage3_bd_mig_7series_0_0_ui_clk $p} msg]} {
        puts "CLKFIX: port $obj 不可写: $msg"
    } else {
        puts "CLKFIX: port $obj 可写, 读后=[get_property CONFIG.CLK_DOMAIN $p]"
    }
}
close_project
exit
