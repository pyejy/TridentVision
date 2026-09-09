    .section .vectors,"ax"
    .org 0x00
    bri   _stub
    .org 0x08
    bri   .
    .org 0x10
    bri   .
    .org 0x18
    bri   .
    .org 0x20
    bri   .
    .org 0x24
_stub:
    addik r1, r0, 0x00000800
    /* 开跑标记 B1B1B1B1 → [0x220] */
    addik r3, r0, 0xB1B1B1B1
    swi   r3, r0, 0x220
    /* r5 = 0x40600000（汇编器自动 imm+addik） */
    addik r5, r0, 0x40600000
    /* STATUS via r5（lwi 不带 imm）→ [0x204] */
    lwi   r6, r5, 8
    swi   r6, r0, 0x204
    /* r5 = 0x44A00000，CFG default via r5 → [0x208] */
    addik r5, r0, 0x44A00000
    lwi   r6, r5, 0x10
    swi   r6, r0, 0x208
    /* rom_addr 写 0x5A5 读回 → [0x20C] */
    addik r6, r0, 0x5A5
    swi   r6, r5, 0x3C
    lwi   r7, r5, 0x3C
    swi   r7, r0, 0x20C
    /* 对照：r0+imm 直读 STATUS（lwi 带 imm）→ [0x210] */
    lwi   r8, r0, 0x40600008
    swi   r8, r0, 0x210
    /* TX FIFO 'U' x3 */
    addik r5, r0, 0x40600004
    addik r6, r0, 0x55
    swi   r6, r5, 0
    swi   r6, r5, 0
    swi   r6, r5, 0
    /* 完成标记 D2D2D2D2 → [0x220] */
    addik r3, r0, 0xD2D2D2D2
    swi   r3, r0, 0x220
_loop:
    bri   _loop
