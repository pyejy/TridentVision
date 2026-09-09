connect -url tcp:127.0.0.1:3121
targets -set -filter {name =~ "MicroBlaze #0*"}
catch {stop}
rst -processor
after 200
dow C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3/fw/build/stage3_fw.elf
puts "RUNFIX: dow 完成，vectors = [mrd -force 0x0 2]"
bpadd 0xC58
con
for {set i 0} {$i < 150} {incr i} {
    after 100
    set st [state]
    if {[string match "*Stopped*" $st]} break
}
puts "RUNFIX: [state] pc=[rrd pc]"
puts "RUNFIX: r3(CFG0) = [rrd r3]"
puts "RUNFIX: r28(jid) = [rrd r28]"
puts "RUNFIX: 期望 CFG0=0x01230000 (pad1 s2 k3 mode0)"
catch {bpremove 0}
con
puts "RUNFIX: 已放行，固件自由跑 139 jobs"
exit
