connect
targets -set -filter {name =~ "*MicroBlaze #*"}
# 单次停核，一次性读 32 个 scratch（避免多次 halt 污染 tick 段探针）
set vals [mrd -force 0x8C300000 32]
set i 0
foreach v $vals {
    if {$i == 0} { puts "idx val" }
    puts "S$i=$v"
    incr i
}
exit
