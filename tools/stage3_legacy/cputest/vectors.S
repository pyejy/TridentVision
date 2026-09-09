    .section .vectors,"ax"
    .org 0x00
    bri   _stub                /* 复位向量 → 本地桩 */
    .org 0x08
    bri   .                    /* SW exception → 自旋 */
    .org 0x10
    bri   .                    /* interrupt → 自旋 */
    .org 0x18
    bri   .                    /* breakpoint → 自旋 */
    .org 0x20
    bri   .                    /* HW/data exception → 自旋 */
    .org 0x24
_stub:
    addik r1, r0, 0x00000800   /* SP = LMB 0x800 */
    brlid r15, main
    nop
    bri   .                    /* main 返回则自旋（不会） */
