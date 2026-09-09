# _stub3.S — 结果经引擎 cfg 寄存器(可读回)报告: DLMB读 / AXI-DDR读 / DLMB写后读
    .text
    .globl _start
_start:
    lwi  r4, r0, 0x44A00004       # CFG0 邮箱
    lwi  r6, r0, 0x00007000
    lwi  r7, r6, 0                # DLMB 读本桩代码字
    nop
    swi  r7, r4, 0                # -> 0x44A00004
    lwi  r6, r0, 0x8A015360
    lwi  r8, r6, 0                # AXI-DDR 读 ROM_BLOB+21720
    nop
    swi  r8, r4, 4                # -> 0x44A00008
    lwi  r9, r0, 0x12345678
    lwi  r6, r0, 0x00007800
    swi  r9, r6, 0                # DLMB 写 0x7800
    nop
    lwi  r10, r6, 0               # DLMB 读回
    nop
    swi  r10, r4, 8               # -> 0x44A0000C
1:  brid  1b
    nop
