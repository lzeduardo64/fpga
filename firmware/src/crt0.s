.section .text.init
.global _start

_start:
    la   sp, _stack_top
    call main

halt:
    j    halt

.section .rodata
.balign 4
.global p1w
p1w:
    .incbin "../build/img.bin" 
