# pre_bitstream.tcl -- impl_1 write_bitstream 步骤前置 hook：
# 范例工程大量顶层端口故意不锁引脚/不指定电平（纯编译验证用途），
# 将 UCIO-1/NSTD-1 降为 Warning 以放行 bitstream 生成。
set_property SEVERITY {Warning} [get_drc_checks UCIO-1]
set_property SEVERITY {Warning} [get_drc_checks NSTD-1]
