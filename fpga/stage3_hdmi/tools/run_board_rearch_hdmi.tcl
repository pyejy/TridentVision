# run_board_rearch_hdmi.tcl — stage3_hdmi REARCH-v1 JTAG 烧板 + 资产灌入 + 固件启动
# 流程对齐 _recover_full.tcl（tf 门控后的实证流程）：
#   fpga 烧新 bit → 盲等 loader 终态（stop 成功=MB 放行）→ bypass=1
#   → dow 权重/rom_blob/rom_rle → dow elf → con
# 资产（REARCH，stage3/assets 由 gen_stage3_assets_rearch.py 生成）：
#   mem_weights.bin 10,187,776B @0x80080000
#   rom_blob.bin      884,736B @0x8A200000（DMA 回退逐字源）
#   rom_rle.bin       157,076B @0x8A300000（杠杆 E 直灌流，fw 每帧 ROM 装载靠它）
# 注意：不灌 mem_input.bin——产线输入来自相机 pool_feed 直灌（与 V1.0 产线一致）。
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [lindex [glob [file join $ROOT "vivado" "tv3h.runs" "impl_rrC" "*.bit"]] 0]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw.elf"]
set A_WT   [file normalize [file join $ROOT ".." "stage3" "assets" "mem_weights.bin"]]
set A_BLOB [file normalize [file join $ROOT ".." "stage3" "assets" "rom_blob.bin"]]
set A_RLE  [file normalize [file join $ROOT ".." "stage3" "assets" "rom_rle.bin"]]
puts "RBH: bit=$BIT"
puts "RBH: bit=[file exists $BIT] elf=[file exists $ELF] wt=[file exists $A_WT] blob=[file exists $A_BLOB] rle=[file exists $A_RLE]"

connect
targets -set -filter {name =~ "*xc7k325t*"}
fpga -f $BIT
puts "RBH: fpga 烧录完成 [clock seconds]（tf loader 自启，盲等终态）"
after 1500

targets -set -filter {name =~ "*MicroBlaze #*"}
set ok 0
for {set i 0} {$i < 90} {incr i} {
    after 2000
    if {![catch {stop} msg]} { set ok 1; break }
}
puts "RBH: 等 MB 放行 ok=$ok（约 [expr {($i+1)*2}]s）[clock seconds]"
if {!$ok} { puts "RBH: 180s 未放行，中止"; exit 1 }
after 200
puts "RBH: TF_STAT=[mrd -force 0x44A00090 1]"
mwr -force 0x44A00094 0x2
puts "RBH: tf bypass=1（读回 [mrd -force 0x44A00094 1]）"

puts "RBH: 灌 mem_weights (10,187,776B @0x80080000)... [clock seconds]"
mwr -force -bin -file $A_WT 0x80080000 10187776
puts "RBH: weights 首字 = [mrd -force 0x80080000 1]"
puts "RBH: 灌 rom_blob (884,736B @0x8A200000)... [clock seconds]"
mwr -force -bin -file $A_BLOB 0x8A200000 884736
puts "RBH: blob 首字 = [mrd -force 0x8A200000 1]"
puts "RBH: 灌 rom_rle (157,076B @0x8A300000)... [clock seconds]"
mwr -force -bin -file $A_RLE 0x8A300000 157076
puts "RBH: rle 表首字 = [mrd -force 0x8A300000 1]（期望 00000055=85）"

rst -processor
dow $ELF
puts "RBH: elf 下载完成，con 运行 [clock seconds]"
con
exit
