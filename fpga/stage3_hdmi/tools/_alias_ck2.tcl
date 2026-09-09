connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
for {set a 0} {$a < 32} {incr a 4} {
    set ad [format "0x%08X" $a]
    puts "AL: $ad = [lindex [mrd -force $ad 1] 1]"
}
con
after 200
exit
