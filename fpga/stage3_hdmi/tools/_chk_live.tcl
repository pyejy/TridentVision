connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "t0: DBG48=[mrd -force 0x44A00048] 84=[mrd -force 0x44A00084] 88=[mrd -force 0x44A00088] tick=[mrd -force 0x8C300020] frmcnt=[mrd -force 0x8C300004]"
after 1200
puts "t1: DBG48=[mrd -force 0x44A00048] 84=[mrd -force 0x44A00084] 88=[mrd -force 0x44A00088] tick=[mrd -force 0x8C300020] frmcnt=[mrd -force 0x8C300004]"
exit
