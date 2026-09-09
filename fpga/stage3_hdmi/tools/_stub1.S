# _stub1.S — 极简: 起步标记 → 单次 DDR 读 → 完成标记 → 停车
    .text
    .globl _start
_start:
    lwi  r4, r0, 0x00007800
    lwi  r6, r0, 0xDEAD0002
    swi  r6, r4, 0            # [0x7800]=DEAD0002 起步标记
    lwi  r3, r0, 0x8A015360   # ROM_BLOB+21720
    lwi  r6, r3, 0            # ← 单次 DDR 读
    nop
    swi  r6, r4, 4            # [0x7804]=读到的字
    lwi  r6, r0, 0xDEAD0003
    swi  r6, r4, 8            # [0x7808]=DEAD0003 完成标记
1:  brid  1b
    nop
