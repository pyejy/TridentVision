connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "t0: DBG48=[mrd -force 0x44A00048] S8=[mrd -force 0x8C300020] S9=[mrd -force 0x8C300024] S10=[mrd -force 0x8C300028] S13=[mrd -force 0x8C300034] S21=[mrd -force 0x8C300054] S22=[mrd -force 0x8C300058] S24=[mrd -force 0x8C300060]"
after 1500
puts "t1: DBG48=[mrd -force 0x44A00048] S8=[mrd -force 0x8C300020] S9=[mrd -force 0x8C300024] S10=[mrd -force 0x8C300028] S13=[mrd -force 0x8C300034] S21=[mrd -force 0x8C300054] S22=[mrd -force 0x8C300058] S24=[mrd -force 0x8C300060]"
exit
