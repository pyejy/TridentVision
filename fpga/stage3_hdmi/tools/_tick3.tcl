connect
targets -set -filter {name =~ "*MicroBlaze #*"}
foreach {n a} {S10 0x8C300028 S11 0x8C30002C S13 0x8C300034 S21 0x8C300054 S22 0x8C300058 S24 0x8C300060} { puts "$n=[mrd -force $a]" }
exit
