connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
puts "CKPT WT@0x0 exp=00295325 act=[mrd -force 0x80080000 1]"
puts "CKPT WT@0x400000 exp=EEE7F5F2 act=[mrd -force 0x80480000 1]"
puts "CKPT WT@0x1000000 exp=10E7F1F0 act=[mrd -force 0x81080000 1]"
puts "CKPT WT@0x1EADFFC exp=F9E90200 act=[mrd -force 0x81F2DFFC 1]"
puts "CKPT ROM3@0x0 exp=0000008B act=[mrd -force 0x8A040000 1]"
puts "CKPT ROM3@0x23F20 exp=02F8D775 act=[mrd -force 0x8A063F20 1]"
puts "CKPT ROM3@0x47E40 exp=00000300 act=[mrd -force 0x8A087E40 1]"
exit
