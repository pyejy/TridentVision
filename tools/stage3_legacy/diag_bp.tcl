connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
rst -processor
after 200
bpadd 0x874
con
# 等断点命中（ROM 预灌 3072 字 + CFG 写，<1s 足够）
for {set i 0} {$i < 50} {incr i} {
    after 100
    set st [state]
    if {[string match "*Stopped*" $st]} break
}
puts "DIAGBP: state = [state]"
puts "DIAGBP: pc = [rrd pc]"
catch {bpremove 0}
puts "DIAGBP: JOBS[0..1] = [mrd -force 0x16EC 26]"
puts "DIAGBP: CFG0/HW/HWO = [mrd -force 0x44A00004 3]"
puts "DIAGBP: ROM_ADDR = [mrd -force 0x44A0003C 1]"
puts "DIAGBP: STATUS = [mrd -force 0x44A00000 1]"
puts "DIAGBP: done"
exit
