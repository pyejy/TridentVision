/* lscript.ld — stage-3 固件链接脚本（M4c）
 * ※ 2026-07-23 第八轮修正：LMB 实为 128KB（lmb_bram Write_Depth_A=32768），
 *   旧注释"实测仅 4KB"是错的；且 BD 中 MicroBlaze M_AXI_IP 未连接，
 *   固件若链到 DDR 取指必死，故代码/数据/堆栈全部放回 LMB。
 *   ※ hdmi 版特例：后处理大缓冲（g_flat 118KB / g_zall 59KB / g_dets 等
 *   共 ~195KB，-fdata-sections 下段名 .bss.g_*）放不下 LMB，经 .ddrbss
 *   输出段放 DDR @0x8800_0000——纯数据访问走 M_AXI_DP（修复后可用），
 *   不取指。已逐一核查这些数组均先写后读，无需 crt0 零初始化（NOLOAD 安全）。
 *   复位/异常向量仍在 LMB 0x0（MicroBlaze C_BASE_VECTORS 默认）。
 */
ENTRY(_start)

MEMORY {
    lmb (rwx) : ORIGIN = 0x00000000, LENGTH = 0x20000         /* 128KB：代码/小数据/堆栈 */
    ddr (rwx) : ORIGIN = 0x88000000, LENGTH = 0x01000000      /* 16MB：后处理大缓冲（数据口） */
}

SECTIONS {
    .vectors 0x00000000 : {
        KEEP(*(.vectors.reset))              /* 0x00：复位 */
        KEEP(*(.vectors.sw_exception))       /* 0x08 */
        KEEP(*(.vectors.interrupt))          /* 0x10 */
        KEEP(*(.vectors.breakpoint))         /* 0x18 */
        KEEP(*(.vectors.hw_exception))       /* 0x20 */
        KEEP(*(.vectors.exception))
        KEEP(*(.vectors.hardware_exception))
        KEEP(*(.vectors))
        KEEP(*(.vectors.*))
    } > lmb

    .text : {
        *(.text)
        *(.text.*)
        *(.gnu.linkonce.t.*)
        . = ALIGN(4);
    } > lmb

    .init : { KEEP(*(.init)) } > lmb
    .fini : { KEEP(*(.fini)) } > lmb

    /* 2026-07-23 硅上破案：ctors/dtors 必须显式 KEEP + 定序（crtbegin 在前）。
     * 否则 --gc-sections 把 crtbegin 的 .ctors=[-1] 头回收，crt 启动循环
     * brald 0x0 → 重启死循环（ESR DOP/EA 乱跳、main 永不执行、ROMA=0）。 */
    . = ALIGN(4);
    .ctors : {
        KEEP(*crtbegin*.o(.ctors))
        KEEP(*(EXCLUDE_FILE(*crtend*.o) .ctors))
        KEEP(*(SORT(.ctors.*)))
        KEEP(*crtend*.o(.ctors))
    } > lmb
    .dtors : {
        KEEP(*crtbegin*.o(.dtors))
        KEEP(*(EXCLUDE_FILE(*crtend*.o) .dtors))
        KEEP(*(SORT(.dtors.*)))
        KEEP(*crtend*.o(.dtors))
    } > lmb

    .rodata : {
        *(.rodata)
        *(.rodata.*)
        *(.gnu.linkonce.r.*)
        . = ALIGN(4);
    } > lmb

    .sdata2 : {
        . = ALIGN(4);
        __sdata2_start = .;
        *(.sdata2)
        *(.sdata2.*)
        *(.gnu.linkonce.s2.*)
        . = ALIGN(4);
        __sdata2_end = .;
    } > lmb

    .sbss2 (NOLOAD) : {
        . = ALIGN(4);
        __sbss2_start = .;
        *(.sbss2)
        *(.sbss2.*)
        *(.gnu.linkonce.sb2.*)
        . = ALIGN(4);
        __sbss2_end = .;
    } > lmb

    .data : {
        . = ALIGN(4);
        __data_start = .;
        *(.data)
        *(.data.*)
        *(.gnu.linkonce.d.*)
        . = ALIGN(4);
        __data_end = .;
    } > lmb

    .sdata : {
        . = ALIGN(4);
        __sdata_start = .;
        *(.sdata)
        *(.sdata.*)
        *(.gnu.linkonce.s.*)
        . = ALIGN(4);
        __sdata_end = .;
    } > lmb

    .sbss (NOLOAD) : {
        . = ALIGN(4);
        __sbss_start = .;
        *(.sbss)
        *(.sbss.*)
        *(.gnu.linkonce.sb.*)
        . = ALIGN(4);
        __sbss_end = .;
    } > lmb

    /* 后处理大缓冲 → DDR（必须排在通用 .bss 规则之前，ld 按出现顺序认领输入段） */
    .ddrbss (NOLOAD) : {
        . = ALIGN(64);
        __ddrbss_start = .;
        KEEP(*(.bss.g_*))   /* Phase 1c：.ddrbss 是 JTAG 工具硬编码地址契约，禁止 gc 回收 */
        . = ALIGN(64);
        __ddrbss_end = .;
    } > ddr

    /* P3c：PL 协处理器交换缓冲（g_amax_buf/g_amseq_buf/s_top_ddr），
     *   排 .ddrbss 之后——契约符号地址不动，新增缓冲不挤 LMB */
    .p3c (NOLOAD) : {
        . = ALIGN(64);
        KEEP(*(.p3c))
        . = ALIGN(64);
    } > ddr

    .bss (NOLOAD) : {
        . = ALIGN(4);
        __bss_start = .;
        *(.bss)
        *(.bss.*)
        *(.gnu.linkonce.b.*)
        *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > lmb

    . = ALIGN(8);
    _SDA2_BASE_ = __sdata2_start + ((__sdata2_end - __sdata2_start) / 2);
    _SDA_BASE_  = __sdata_start  + ((__sdata_end  - __sdata_start)  / 2);

    .heap (NOLOAD) : {
        . = ALIGN(8);
        _heap_start = .;
        . += 0x4000;                /* 16KB heap（源码无 malloc/calloc/realloc；归因计数器挤占 LMB，缩堆补位） */
        _heap_end = .;
    } > lmb

    .stack (NOLOAD) : {
        . = ALIGN(8);
        . += 0x4000;                /* 16KB stack */
        _stack = .;
    } > lmb

    _end = .;
    end = .;
}
