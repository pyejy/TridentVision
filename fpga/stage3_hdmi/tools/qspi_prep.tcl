# qspi_prep.tcl — §34：rr3 路由 dcp 直出 QSPI 专用 bit（厂商教程7属性）+ write_cfgmem mcs
# 不动 impl_rr3 原 bit；配置控制器属性仅影响上电配置接口/速率，逻辑内容与 rr3 完全同一。
open_project vivado/tv3h.xpr
open_run impl_rr3

# 厂商教程 14《FPGA启动的MCS文件固化》板级验证档：SPIx4 / 50MHz / COMPRESS
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullup [current_design]
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

write_bitstream -force bit_release/stage3_hdmi_top_rr3_qspi.bit
puts "QSPI_BIT_WRITTEN"

write_cfgmem -force -format mcs -size 32 -interface SPIx4 \
    -loadbit {up 0x0 bit_release/stage3_hdmi_top_rr3_qspi.bit} \
    -file bit_release/stage3_hdmi_top_rr3_qspi.mcs
puts "QSPI_MCS_WRITTEN"
exit 0
