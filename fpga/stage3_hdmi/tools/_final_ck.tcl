connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
puts [format "FINAL: S7(bisect)=%s S0(infer)=%s S1(gframe)=%s S3(shown)=%s WD=%s" \
  [lindex [mrd -force 0x8C30001C 1] 1] [lindex [mrd -force 0x8C300000 1] 1] \
  [lindex [mrd -force 0x8C300004 1] 1] [lindex [mrd -force 0x8C30000C 1] 1] \
  [lindex [mrd -force 0x44A0008C 1] 1]]
exit
