# _prefill_rombmp.tcl — 仅补灌 rom_bmp@0x8A000000（56380 字=文件实长）
# ※ 2026-07-29 修正：原误写 66761 字（超出 rom_bmp.bin 实长 56380），尾部 10381 字
#   为越界垃圾（回读证实 56380+ 区段 0x0000FFFF 连跑），与本验证无关但属隐患。
# 背景：TF 镜像（gen_tf_image.py）只含 weights+rom_bmp3 两段；fw boot 首帧与 ATTN 校验
#   读 ROM_BLOB=0x8A000000（v2 全量 RLE 流），TF 自启后该区为 DDR 衰变垃圾，必须 JTAG 补灌
#   （产品化缺口，镜像需加第三段——§32.3.3 待办）。
# 不重烧 FPGA、不动 weights/rom3/input 区。
set ROOT  [file normalize [file join [file dirname [info script]] ".."]]
set A_ROM [file normalize [file join $ROOT ".." "stage3" "assets" "rom_bmp.bin"]]
puts "ROMBMP: file=[file exists $A_ROM] size=[file size $A_ROM]"
connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 300
mwr -force -bin -file $A_ROM 0x8A000000 56380
puts "ROMBMP: 首字回读 = [mrd -force 0x8A000000 1]（压缩流，无固定期望值；00400000 为历史实测）"
puts "ROMBMP: done"
exit
