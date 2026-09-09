connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set prev ""
for {set i 1} {$i <= 60} {incr i} {
    set v [lindex [mrd -force 0x44A00048 1] 1]
    scan $v %x n
    set gvcp [expr ($n >> 5) & 0x1F]
    set g2d  [expr ($n >> 13) & 0xF]
    set lc   [expr ($n >> 17) & 0x1FF]
    set tck  [lindex [mrd -force 0x8C300020 1] 1]
    set cur "$gvcp/$g2d"
    set mark ""
    if {$cur ne $prev} { set mark "  <<< gvcp/g2d TRANSITION" }
    puts "t=[expr $i*2]s gvcp=$gvcp g2d=$g2d linecnt=$lc tick=$tck$mark"
    set prev $cur
    after 2000
}
exit
