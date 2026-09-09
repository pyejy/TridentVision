# _stub_mbrd.S — MB 真实核读路径测试：读 ROM_BLOB+21720(12字)+weights(4字) → LMB 0x7800
    .text
    .globl _start
_start:
    lwi  r3, r0, 0x8A015360     # ROM_BLOB + 21720*4（ATTN jid58 hdr）
    lwi  r4, r0, 0x00007800     # LMB 结果区
    lwi  r5, r0, 12
1:
    lwi  r6, r3, 0
    nop
    swi  r6, r4, 0
    addik r3, r3, 4
    addik r4, r4, 4
    addik r5, r5, -1
    bneid r5, 1b
    nop
    lwi  r3, r0, 0x80080000     # weights 基址 4 字
    lwi  r5, r0, 4
2:
    lwi  r6, r3, 0
    nop
    swi  r6, r4, 0
    addik r3, r3, 4
    addik r4, r4, 4
    addik r5, r5, -1
    bneid r5, 2b
    nop
3:
    brid  3b                     # 停在此环
    nop
