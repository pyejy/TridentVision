# _licstub_ok.S — license 正确 key 解锁桩：KEY0/KEY1/KEY2 全对（KEY2 触发比对）
# KEY = F0E1D2C3B4A5968778695A4B —— 示例占位符（非真实设备值；实际用法：keygen.bat <本机实测指纹> 生成）
    .text
    .globl _start
_start:
    lwi  r4, r0, 0x00007800
    lwi  r6, r0, 0xDEAD0020
    swi  r6, r4, 0            # [0x7800]=DEAD0020 起步标记
    lwi  r5, r0, 0x44A00210
    lwi  r6, r0, 0xF0E1D2C3
    swi  r6, r5, 0            # KEY0（高 32bit）
    lwi  r5, r0, 0x44A00214
    lwi  r6, r0, 0xB4A59687
    swi  r6, r5, 0            # KEY1
    lwi  r5, r0, 0x44A00218
    lwi  r6, r0, 0x78695A4B
    swi  r6, r5, 0            # KEY2 → 触发比对（期望 unlock_full）
    lwi  r6, r0, 0xDEAD0021
    swi  r6, r4, 4            # [0x7804]=DEAD0021 完成标记
1:  brid  1b
    nop
