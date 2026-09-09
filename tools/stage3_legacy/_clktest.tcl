create_project -in_memory -part xc7k325tffg676-2 t
create_ip -name clk_wiz -vendor xilinx.com -library ip -version 6.0 -module_name clk_wiz_test
set_property -dict [list CONFIG.PRIM_IN_FREQ {50.000} CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {800.000} CONFIG.CLKOUT2_USED {true} CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {200.000} CONFIG.CLKOUT3_USED {true} CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {75.000} CONFIG.RESET_TYPE {ACTIVE_LOW} CONFIG.USE_LOCKED {true} CONFIG.USE_RESET {true}] [get_ips clk_wiz_test]
generate_target all [get_ips clk_wiz_test]
foreach p [lsort [list_property [get_ips clk_wiz_test]]] { if {[string match *CLKOUT* $p] || [string match *MMCM* $p]} { catch { puts "PROP: $p = [get_property $p [get_ips clk_wiz_test]]" } } }
