# _licstub_bad.S — license 错误 key 反例桩：KEY0/KEY1 正确 + KEY2^0xDEADBEEF
# 目的：用 MB AXIL 主（AW-first）绕过 MDM W-first 触发的 demux 流浪 W bug
# KEY = F0E1D2C3B4A5968778695A4B（示例占位符），KEY2bad = 0x78695A4B ^ 0xDEADBEEF = 0xB5A69788
    .text
    .globl _start
_start:
    lwi  r4, r0, 0x00007800
    lwi  r6, r0, 0xDEAD0010
    swi  r6, r4, 0            # [0x7800]=DEAD0010 起步标记
    lwi  r5, r0, 0x44A00210
    lwi  r6, r0, 0xF0E1D2C3
    swi  r6, r5, 0            # KEY0（高 32bit）
    lwi  r5, r0, 0x44A00214
    lwi  r6, r0, 0xB4A59687
    swi  r6, r5, 0            # KEY1
    lwi  r5, r0, 0x44A00218
    lwi  r6, r0, 0xB5A69788
    swi  r6, r5, 0            # KEY2bad → 触发比对（期望拒绝）
    lwi  r6, r0, 0xDEAD0011
    swi  r6, r4, 4            # [0x7804]=DEAD0011 完成标记
1:  brid  1b
    nop
