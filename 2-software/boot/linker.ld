ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 64K
}

STACK_SIZE = 4K;

SECTIONS
{
    .text : {
        KEEP(*(.text.start))        
        *(.text .text.*)
    } > RAM

    .rodata : {
        . = ALIGN(4);
        *(.rodata .rodata.*)
        *(.srodata .srodata.*)
        . = ALIGN(4);
    } > RAM

    .data : {
        . = ALIGN(4);
        *(.sdata .sdata.*)
        *(.data .data.*)
        . = ALIGN(4);
    } > RAM

    .bss (NOLOAD) : {
        . = ALIGN(4);
        _bss_start = .;
        *(.sbss .sbss.*)
        *(.bss .bss.*)
        *(COMMON)
        . = ALIGN(4);
        _bss_end = .;
    } > RAM

    . = ALIGN(16);
    _heap_start = .;

    _stack_top   = ORIGIN(RAM) + LENGTH(RAM);
    _stack_limit = _stack_top - STACK_SIZE;
    _heap_end    = _stack_limit;

    /DISCARD/ : { *(.eh_frame*) *(.comment) *(.riscv.attributes) }
}

ASSERT(_heap_start <= _stack_limit, "RAM overflow: code+data+bss leave no room for the stack")
