set ELF "C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3_hdmi/fw/build/tv3h_fw.elf.bak_opt34"
connect
targets -set -filter {name =~ "*MicroBlaze #0*"}
catch {stop}
after 300
rst -processor
after 300
dow $ELF
puts "SWAPBACK: dow done -> con"
con
exit
