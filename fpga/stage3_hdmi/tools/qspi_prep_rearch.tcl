# qspi_prep_rearch.tcl — REARCH-v1 QSPI 固化 prep：rrC 路由 dcp + REARCH fw.elf（LMB 上电自载）
# 链路与 qspi_prep3.tcl 相同；impl_rrC = WNS+0.088 时序收敛位流。
# fw.elf = 2026-08-05 重建（含 SCRATCH 整页自清，防 DDR 上电残留触发 bisect 旁路）。
open_project vivado/tv3h.xpr

add_files -norecurse [file normalize fw/build/tv3h_fw.elf]
set_property SCOPED_TO_REF tv3h_bd [get_files tv3h_fw.elf]
set_property SCOPED_TO_CELLS microblaze_0 [get_files tv3h_fw.elf]
puts "ELF_ASSOCIATED: [get_files tv3h_fw.elf] scoped_to_cells=[get_property SCOPED_TO_CELLS [get_files tv3h_fw.elf]]"

open_run impl_rrC
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullup [current_design]
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

write_bitstream -force bit_release/stage3_hdmi_top_rrC_qspi_fw_rearch.bit
puts "QSPI_REARCH_BIT_WRITTEN"

write_cfgmem -force -format mcs -size 32 -interface SPIx4 \
    -loadbit {up 0x0 bit_release/stage3_hdmi_top_rrC_qspi_fw_rearch.bit} \
    -file bit_release/stage3_hdmi_top_rrC_qspi_fw_rearch.mcs
puts "QSPI_REARCH_MCS_WRITTEN"
exit 0
