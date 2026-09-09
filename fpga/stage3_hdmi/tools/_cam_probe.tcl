connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "t0: S1_frm=[mrd -force 0x8C300004] tail0=[mrd -force 0x8C0FFFBC] tail1=[mrd -force 0x8C1FFFBC] tail2=[mrd -force 0x8C2FFFBC]"
puts "t0: DBG48=[mrd -force 0x44A00048] F84=[mrd -force 0x44A00084] F88=[mrd -force 0x44A00088]"
after 3000
puts "t1: S1_frm=[mrd -force 0x8C300004] tail0=[mrd -force 0x8C0FFFBC] tail1=[mrd -force 0x8C1FFFBC] tail2=[mrd -force 0x8C2FFFBC]"
puts "t1: DBG48=[mrd -force 0x44A00048] F84=[mrd -force 0x44A00084] F88=[mrd -force 0x44A00088]"
exit
