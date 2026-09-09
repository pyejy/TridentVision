# lic_lmb_probe.tcl — LMB 写读一致性 / dow 验证 / stp 取指 / rst 影响 四连测
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300

# T1: MDM→LMB 写读一致性
mwr -force 0x00000000 0xABCD1234
puts "T1_LMB0_AFTER_MWR=[mrd -force 0x00000000 1]"

# T2: dow 后立即验证
dow "tools/_licstub_bad.elf"
puts "T2_LMB_AFTER_DOW=[mrd -force 0x00000000 4]"

# T3: stp x3，同步看 pc/r4/LMB[0]
for {set i 1} {$i <= 3} {incr i} {
    catch {stp} e
    if {$e ne ""} { puts "T3_STP$i=ERR"; break }
    puts "T3_STP$i pc=[lindex [rrd pc] end] r4=[lindex [rrd r4] end] lmb0=[lindex [lindex [mrd -force 0x00000000 1] 0] end]"
}

# T4: rst -processor 后 LMB 内容是否还在
rst -processor
after 300
puts "T4_LMB0_AFTER_RST=[mrd -force 0x00000000 1]"
puts "T4_PC_AFTER_RST=[rrd pc]"
exit
