OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 8K
    ROM (rx)  : ORIGIN = 0x80000000, LENGTH = 24K
}

SECTIONS
{
    /* Código e constantes ficam na ROM */
    .text :
    {
        KEEP(*(.text.init))
        *(.text)
        *(.text.*)
    } > ROM

    .rodata :
    {
        *(.rodata)
        *(.rodata.*)
    } > ROM

    /* Dados inicializados ficam na RAM */
    .data :
    {
        *(.data)
        *(.data.*)
    } > RAM AT> ROM

    /* Dados não inicializados ficam na RAM */
    .bss (NOLOAD) :
    {
        *(.bss)
        *(.bss.*)
        *(COMMON)
    } > RAM

    /* Símbolos úteis para o programa */
    _stack_top = ORIGIN(RAM) + LENGTH(RAM);
    _heap_start = ADDR(.bss) + SIZEOF(.bss);

    /* Não precisamos dessas seções */
    /DISCARD/ :
    {
        *(.comment)
        *(.riscv.attributes)
    }
}
