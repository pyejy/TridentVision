setws C:/Users/ASUS/Documents/kimi/workspace/TridentVision_auto_work/stage3/stage3_vitis
platform active stage3_plat
domain active standalone_domain
bsp config stdin axi_uartlite_0
bsp config stdout axi_uartlite_0
bsp regenerate
platform generate -domains standalone_domain
puts "STAGE3FW: bsp built"
