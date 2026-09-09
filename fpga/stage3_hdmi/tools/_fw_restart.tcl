connect
targets -set -filter {name =~ "*MicroBlaze #*"}
rst -processor
after 500
con
puts "FW_RESTARTED"
exit
