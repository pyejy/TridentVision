# _burn_guard.tcl — GUARD 固件烧板：bit_release 的 rrC 位流 + REARCH 资产 + 固件
# 流程同 run_board_rearch_hdmi.tcl，仅 BIT 改指 bit_release（runs 目录无 impl_rrC）
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set BIT   [file join $ROOT "vivado" "tv3h.runs" "impl_1" "stage3_hdmi_top.bit"]
set ELF   [file join $ROOT "fw" "build" "tv3h_fw_guard.elf"]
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
