connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "state before: [state]"
con
after 3000
set a [mrd -force 0x8C300000 1]
after 5000
set b [mrd -force 0x8C300000 1]
puts "infer after resume: $a -> $b"
exit
