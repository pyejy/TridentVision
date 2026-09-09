# diag_rearch2.tcl — read engine cfg regs to identify the hung job (ASCII only)
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
puts "DIAG2: state=[state]"
foreach {name a} {CTRL 0x44A00000 CFG0 0x44A00004 HW 0x44A00008 HWO 0x44A0000C TILE 0x44A00010 FLAG 0x44A0001C IN0 0x44A0002C IN1 0x44A00030 WB 0x44A00034 OUT 0x44A00038 CYCMAC 0x44A0004C CYCTOT 0x44A00050} {
    puts "DIAG2: $name = [mrd -force $a]"
}
