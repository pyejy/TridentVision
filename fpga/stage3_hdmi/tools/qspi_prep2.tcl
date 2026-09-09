# qspi_prep2.tcl — §34 v2：rr3 路由 dcp + tv3h_fw.elf 关联（LMB 上电自载）+ QSPI 属性 → bit/mcs v2
# 根因：v1 自启链 TF 加载 done=1 全绿，但 LMB 无固件（构建链从未关联 ELF，
#       JTAG 流靠 dow 喂）→ MB 跑全零存储、推理不起。LMB=128KB，fw=50.7KB 余量充足。
open_project vivado/tv3h.xpr

add_files -norecurse [file normalize fw/build/tv3h_fw.elf]
set_property SCOPED_TO_REF tv3h_bd [get_files tv3h_fw.elf]
set_property SCOPED_TO_CELLS microblaze_0 [get_files tv3h_fw.elf]
puts "ELF_ASSOCIATED: [get_files tv3h_fw.elf] scoped_to_cells=[get_property SCOPED_TO_CELLS [get_files tv3h_fw.elf]]"

open_run impl_rr3
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullup [current_design]
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

write_bitstream -force bit_release/stage3_hdmi_top_rr3_qspi_fw.bit
puts "QSPI_FW_BIT_WRITTEN"

write_cfgmem -force -format mcs -size 32 -interface SPIx4 \
    -loadbit {up 0x0 bit_release/stage3_hdmi_top_rr3_qspi_fw.bit} \
    -file bit_release/stage3_hdmi_top_rr3_qspi_fw.mcs
puts "QSPI_FW_MCS_WRITTEN"
exit 0
