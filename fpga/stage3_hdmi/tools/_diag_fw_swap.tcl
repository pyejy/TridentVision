# _diag_fw_swap.tcl — 热切换到指定 elf（参数写死在文件里，防 argv 不确定性）
set ELF "C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3_hdmi/fw/build/tv3h_fw.elf.bak_rearch"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300
rst -processor
after 300
dow $ELF
puts "SWAP: dow done -> con"
con
exit
