# _eng_state.tcl — 读引擎挂死狩猎镜像: 0x54={mst,state,at_m,at_d} 0x58={at_h,at_n,ld_i}
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
puts "ES: R_CTRL   = [mrd -force 0x44A00000]"
puts "ES: DBG_0x54 = [mrd -force 0x44A00054]"
puts "ES: DBG_0x58 = [mrd -force 0x44A00058]"
puts "ES: cyc_mac  = [mrd -force 0x44A0004C]"
puts "ES: cyc_tot  = [mrd -force 0x44A00050]"
puts "ES: TF_STAT  = [mrd -force 0x44A00090]"
after 1000
puts "ES: --- 1s 后复查(状态是否迁移) ---"
puts "ES: DBG_0x54 = [mrd -force 0x44A00054]"
puts "ES: DBG_0x58 = [mrd -force 0x44A00058]"
puts "ES: cyc_tot  = [mrd -force 0x44A00050]"
con
after 300
exit
