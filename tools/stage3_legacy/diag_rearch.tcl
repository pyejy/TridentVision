# diag_rearch.tcl — REARCH 首帧未起诊断（ASCII only）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "DIAG: MB state = [state]"
for {set i 0} {$i < 3} {incr i} {
    puts "DIAG: PC sample $i = [rrd pc]"
    after 300
}
puts "DIAG: engine CTRL(0x44A00000) = [mrd -force 0x44A00000]"
puts "DIAG: engine CYCTOT(0x44A00050) = [mrd -force 0x44A00050]"
puts "DIAG: stat page magic/frm/tot/mac:"
puts "DIAG:   [mrd -force 0x83F00000 4]"
puts "DIAG: model.0 act region head (0x82000000 4):"
puts "DIAG:   [mrd -force 0x82000000 4]"
puts "DIAG: input head (0x80000000 2):"
puts "DIAG:   [mrd -force 0x80000000 2]"
