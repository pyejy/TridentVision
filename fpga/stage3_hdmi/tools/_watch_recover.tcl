connect
targets -set -filter {name =~ "*MicroBlaze #*"}
set prev_gvcp -1; set prev_g2d -1
for {set i 1} {$i <= 45} {incr i} {
    set v [lindex [mrd -force 0x44A00048 1] 1]
    scan $v %x n
    set gvcp [expr ($n >> 5) & 0x1F]
    set g2d  [expr ($n >> 13) & 0xF]
    set lc   [expr ($n >> 17) & 0x1FF]
    set tck  [lindex [mrd -force 0x8C300020 1] 1]
    scan $tck %x tv
    set mark ""
    if {$gvcp != $prev_gvcp || $g2d != $prev_g2d} { set mark "  <<< TRANSITION" }
    puts "t=[expr $i*2]s gvcp=$gvcp g2d=$g2d linecnt=$lc tick=$tck$mark"
    set prev_gvcp $gvcp; set prev_g2d $g2d
    after 2000
}
exit
