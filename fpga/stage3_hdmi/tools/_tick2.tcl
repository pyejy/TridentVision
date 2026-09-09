connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "S9=[mrd -force 0x8C300024] S10=[mrd -force 0x8C300028] S11=[mrd -force 0x8C30002C] S12=[mrd -force 0x8C300030] S13=[mrd -force 0x8C300034]"
puts "S20=[mrd -force 0x8C300050] S21=[mrd -force 0x8C300054] S22=[mrd -force 0x8C300058] S24=[mrd -force 0x8C300060]"
puts "DBG48=[mrd -force 0x44A00048] F84=[mrd -force 0x44A00084] F88=[mrd -force 0x44A00088]"
exit
