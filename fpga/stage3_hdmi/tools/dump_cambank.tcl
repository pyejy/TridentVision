# dump_cambank.tcl — 抓相机 bank0/1/2 各前 614400B（640×480 RGB565 一帧）
set ROOT [file normalize [file join [file dirname [info script]] ".."]]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
foreach b {0 1 2} {
    set addr [expr {0x8C000000 + $b*0x100000}]
    mrd -force -bin -file [file join $ROOT "dumps" "cambank$b.bin"] $addr 614400
    puts "DUMPBANK: bank$b @0x[format %08X $addr] done"
}
con
exit
