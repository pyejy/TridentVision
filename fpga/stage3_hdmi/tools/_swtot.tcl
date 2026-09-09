connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x8C30001C 0
after 6000
puts "SW=0 写入完成，请 UART 听 20s"
mwr -force 0x8C30001C 4
after 6000
puts "SW=4 写入完成，请 UART 听 20s"
mwr -force 0x8C30001C 0
exit
