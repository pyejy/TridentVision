# qspi_prep3.tcl — §34 v5：rr3 impl + tv3h_fw.elf(v5=修复③g_ndet=0+修复④cam_rect clamp)
# 与 prep2 同链；输出独立文件名保 v2 不覆盖。memdata 按路径重读盘 → 拾 Jul30 00:43 v5 ELF。
open_project vivado/tv3h.xpr

add_files -norecurse [file normalize fw/build/tv3h_fw.elf]
set_property SCOPED_TO_REF tv3h_bd [get_files tv3h_fw.elf]
set_property SCOPED_TO_CELLS microblaze_0 [get_files tv3h_fw.elf]
puts "ELF_ASSOCIATED: [get_files tv3h_fw.elf] scoped_to_cells=[get_property SCOPED_TO_CELLS [get_files tv3h_fw.elf]]"
puts "ELF_MD5_EXPECT: 71e656d101478b8a935b47e1c052cabc (v5, 140564B, Jul30 00:43)"

open_run impl_rr3
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullup [current_design]
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

write_bitstream -force bit_release/stage3_hdmi_top_rr3_qspi_fw_v5.bit
puts "QSPI_FW_V5_BIT_WRITTEN"

write_cfgmem -force -format mcs -size 32 -interface SPIx4 \
    -loadbit {up 0x0 bit_release/stage3_hdmi_top_rr3_qspi_fw_v5.bit} \
    -file bit_release/stage3_hdmi_top_rr3_qspi_fw_v5.mcs
puts "QSPI_FW_V5_MCS_WRITTEN"
exit 0
