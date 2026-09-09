# _stub2.S — AXI 写 / DLMB 读 / DLMB 写后读 三路分离, 结果经 AXI 写 SCRATCH[8..11]
    .text
    .globl _start
_start:
    lwi  r4, r0, 0x8C300020       # SCRATCH[8]
    lwi  r6, r0, 0xDEAD0010
    swi  r6, r4, 0                # S8=DEAD0010 (AXI 写实证)
    lwi  r6, r0, 0x00007000
    lwi  r7, r6, 0                # DLMB 读 0x7000(本桩代码字)
    swi  r7, r4, 4                # S9 = DLMB 读到的值
    lwi  r8, r0, 0x12345678
    lwi  r9, r0, 0x00007800
    swi  r8, r9, 0                # DLMB 写 0x7800=12345678
    nop
    lwi  r10, r9, 0               # DLMB 读回
    nop
    swi  r10, r4, 8               # S10 = 读回值
    lwi  r6, r0, 0xDEAD0013
    swi  r6, r4, 12               # S11=DEAD0013 完成标记
1:  brid  1b
    nop
