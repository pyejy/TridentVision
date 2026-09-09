# lic_stub_step.tcl — 桩执行单步取证：dow 后 LMB 内容与 PC、con 后 PC 与标记
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300
puts "STEP_STATE0=[state]"
rst -processor
after 300
dow "tools/_licstub_bad.elf"
puts "STEP_PC_AFTER_DOW=[rrd pc]"
puts "STEP_LMB0=[mrd -force 0x00000000 8]"
puts "STEP_MARKS_PRE=[mrd -force 0x00007800 2]"
con
after 500
catch {stop}
after 200
puts "STEP_PC_AFTER_RUN=[rrd pc]"
puts "STEP_MARKS_POST=[mrd -force 0x00007800 2]"
catch {puts "STEP_STATUS=[mrd 0x44A00200]"}
exit
