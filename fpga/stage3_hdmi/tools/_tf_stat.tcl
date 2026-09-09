connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
for {set i 0} {$i < 4} {incr i} {
    set raw [mrd -force 0x44A00090 1]
    set v [lindex [split $raw ":"] end]
    set v [string trim $v]
    scan $v "%x" val
    set done  [expr {($val >> 31) & 1}]
    set err   [expr {($val >> 30) & 1}]
    set ecode [expr {($val >> 26) & 0xF}]
    set state [expr {($val >> 22) & 0xF}]
    set retry [expr {($val >> 18) & 0xF}]
    set sec   [expr {$val & 0x3FFFF}]
    puts [format "TFSTAT t+%02ds: raw=%s done=%d err=%d ecode=%d state=%d retry=%d sec=%d" [expr {$i*5}] $v $done $err $ecode $state $retry $sec]
    after 5000
}
exit
