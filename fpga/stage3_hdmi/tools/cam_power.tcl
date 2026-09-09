# cam_power.tcl — M5c 相机电源远程控制（CFG 0x44A00044；POLFIX 后统一低有效写法）
# 硬件实锤：cam_pwr 继电器**低有效**（pin=0=相机开，2026-07-24 0x48 调试总线硅上实锤）。
# 寄存器：bit0 pwr_req / bit1 pol_inv，引脚 pin = pwr_req ^ pol_inv。
# POLFIX（RTL 复位默认 pol_inv=1）后唯一正确写法：on=写3（pin=0 开）/ off=写2（pin=1 关）。
# 勿再写 0/1（pol=0 直控态：写0=误开、写1=关死——历史"写1=关死"默认已根除）。
# 用法: xsct.bat cam_power.tcl [on|off|cycle|read]
#   on    : 写 3，立即上电
#   off   : 写 2，立即断电
#   cycle : 写 2 断 10 秒（铁律）→ 写 3 上电（相机 boot ~10-20s，GVCP 心跳失败自动全量重初始化）
#   read  : 读回寄存器（期望稳态 = 3）
set cmd [lindex $argv 0]
if {$cmd eq ""} { set cmd "read" }

connect
targets -set -filter {name =~ "*MicroBlaze #*"}
catch {stop}
after 200

switch -- $cmd {
    on    { mwr -force 0x44A00044 3;            puts "CAMPWR: 已写 3（pin=0，上电）" }
    off   { mwr -force 0x44A00044 2;            puts "CAMPWR: 已写 2（pin=1，断电）" }
    cycle {
        mwr -force 0x44A00044 2
        puts "CAMPWR: 已断电（写2），等 10s（铁律）..."
        after 10000
        mwr -force 0x44A00044 3
        puts "CAMPWR: 已上电（写3，pin=0；相机 boot 中，GVCP 将自动重初始化）"
    }
    default { puts "CAMPWR: 读回 = [mrd -force 0x44A00044 1]（期望稳态=3）" }
}
con
exit
