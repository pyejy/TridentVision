# _stub4.S — 纯写三路分离(常量, 无读依赖): AXI-Lite / DLMB / AXI-DDR
    .text
    .globl _start
_start:
    lwi  r4, r0, 0x44A00004
    lwi  r6, r0, 0xCAFE0042
    swi  r6, r4, 0            # CFG0 <= CAFE0042
    lwi  r6, r0, 0x12345678
    lwi  r7, r0, 0x00007800
    swi  r6, r7, 0            # LMB 0x7800 <= 12345678
    lwi  r6, r0, 0x8C300020
    lwi  r8, r0, 0x5A5A0001
    swi  r8, r6, 0            # DDR SCRATCH[8] <= 5A5A0001
1:  brid  1b
    nop
