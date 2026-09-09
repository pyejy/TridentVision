connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
proc rd {a} { set r [mrd -force $a 1]; scan [lindex $r 1] %x v; return $v }
puts [format "GF: guard=%u ema=%u enters=%u infer=%u ndet=%u shown=%u bisect=%08X" \
  [rd 0x8C300080] [rd 0x8C30008C] [rd 0x8C300090] [rd 0x8C300000] [rd 0x8C300008] [rd 0x8C30000C] [rd 0x8C30001C]]
exit
