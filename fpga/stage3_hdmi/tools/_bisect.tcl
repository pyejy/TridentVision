connect
targets -set -filter {name =~ "*MicroBlaze #*"}
mwr -force 0x8C30001C 0
after 3000
foreach sw {0 1 2} {
    mwr -force 0x8C30001C $sw
    after 2500
    set a [mrd -force 0x8C300000 1]
    after 8000
    set b [mrd -force 0x8C300000 1]
    scan [lindex $a 1] %x va
    scan [lindex $b 1] %x vb
    puts "SW=$sw frames=[expr $vb-$va] fps=[expr ($vb-$va)/8.0]"
}
mwr -force 0x8C30001C 0
exit
