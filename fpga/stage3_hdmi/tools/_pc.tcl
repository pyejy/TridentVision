connect
targets -set -filter {name =~ "*MicroBlaze #*"}
stop
after 200
puts [rrd pc]
puts [rrd r14]
con
exit
