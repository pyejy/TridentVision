# _fw_writeck.tcl — 当前零 rst 启动态: dow M4D fw, 看 SCRATCH 是否滚动 + CFG0 是否落值
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set ELFM4D [file join $ROOT "fw" "build" "tv3h_fw_m4d.elf"]
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force 0x44A00004 0x0
puts "FWCK: dow M4D(不 rst)..."
dow $ELFM4D
puts "FWCK: PC0 = [rrd pc]"
con
after 8000
catch {stop}
after 200
puts "FWCK: 8s 后 PC = [rrd pc]"
puts "FWCK: SCRATCH[0..7]:"
for {set a 0} {$a < 32} {incr a 4} {
    set ad [format "0x8C3000%02X" $a]
    puts "FWCK: $ad = [lindex [mrd -force $ad 1] 1]"
}
puts "FWCK: CFG0 = [mrd -force 0x44A00004 1]"
puts "FWCK: HW   = [mrd -force 0x44A00008 1]"
con
after 200
exit
