connect
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 300
rst -system
after 1000
con
puts "SYS_RESET_DONE"
exit
