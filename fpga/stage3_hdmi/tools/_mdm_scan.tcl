connect
after 1500
targets -set -nocase -filter {name =~ "*xc7k325t*"}
after 3000
puts "all targets:"
puts [targets]
catch {puts "try mb filter:"}
if {[catch {targets -set -nocase -filter {name =~ "*MicroBlaze*"}; puts "MB OK"} e]} { puts "mb err: $e" }
disconnect
exit
