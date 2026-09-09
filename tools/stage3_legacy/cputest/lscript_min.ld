ENTRY(_start)
MEMORY { lmb (rwx) : ORIGIN = 0x00000000, LENGTH = 0x1000 }
SECTIONS {
    .vectors 0x00000000 : { KEEP(*(.vectors)) } > lmb
    .text : { *(.text.start) *(.text) *(.text.*) *(.rodata) *(.rodata.*) *(.data) *(.data.*) } > lmb
    .bss : { *(.bss) *(.bss.*) } > lmb
}
