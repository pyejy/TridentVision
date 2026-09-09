# p6_bank_probe.tcl — 读三 bank 的 stamp 右竖边/左竖边 DDR 原值
# (x,y) 字节偏移 = y*1280 + x*2；x=638/639 同 32 位字（低半 638 高半 639）
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200
foreach {bn base} {0 0x8C000000 1 0x8C100000 2 0x8C200000} {
    # y=10: x=638/639 字 = base + 10*1280+1276 = base+14076
    set a1 [format 0x%X [expr $base + 14076]]
    # y=10: x=0/1 字 = base + 12800
    set a2 [format 0x%X [expr $base + 12800]]
    # y=0 顶边: x=638/639 字 = base + 1276
    set a3 [format 0x%X [expr $base + 1276]]
    # y=100: x=638/639 字 = base + 100*1280+1276 = base+129276
    set a4 [format 0x%X [expr $base + 129276]]
    puts "P6B: bank$bn y10_x639=$a1=[mrd -force $a1 1] y10_x0=$a2=[mrd -force $a2 1] y0_x639=$a3=[mrd -force $a3 1] y100_x639=$a4=[mrd -force $a4 1]"
}
puts "P6B: DONE"
exit
