# lic_probe_tgt.tcl — JTAG target 侦查：列出 hw_server 下全部可用 target
connect
puts "PROBE: connect ok"
puts "PROBE: targets=[targets]"
catch {puts "PROBE: jtag targets=[jtag targets]"}
exit
