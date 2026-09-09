connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
for {set a 0} {$a < 256} {incr a 4} {
    set addr [format "0x44A000%02X" $a]
    set raw [mrd -force $addr 1]
    set v [string trim [lindex [split $raw ":"] end]]
    if {![string match "DEAD*" $v]} {
        puts "REGMAP $addr = $v"
    }
}
puts "REGMAP scan done"
exit
