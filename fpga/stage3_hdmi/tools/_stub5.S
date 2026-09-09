# _stub5.S — 最小: 无 imm 立即数存储 → LMB 0x1000; 大立即数存储 → CFG0
    .text
    .globl _start
_start:
    lwi  r5, r0, 0x1000       # 单指令(0x1000<0x8000)
    lwi  r6, r0, 0x55AA       # 单指令
    swi  r6, r5, 0            # LMB 0x1000 <= 0x000055AA
    lwi  r7, r0, 0x44A00004   # 自动 imm 展开
    lwi  r8, r0, 0x1234       # 单指令
    swi  r8, r7, 0            # CFG0 <= 0x00001234
1:  brid  1b
    nop
